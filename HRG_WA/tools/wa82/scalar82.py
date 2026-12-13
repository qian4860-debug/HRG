"""第82号静态改线工具。源 SLX 和 shape82 的编译快照只读，不执行模型回调。
每个端口按编译宽度拆成一组标量引脚。所有矩阵系数仍由原模型工作区表达式计算。
"""
from pathlib import Path
from collections import defaultdict
from copy import deepcopy
import zipfile, json, re, argparse, math, uuid
import xml.etree.ElementTree as ET

def prop(b,n,default=''):
    return next((v.text for v in b.findall('P') if v.get('Name')==n),default)

def put(b,n,v):
    q=b.find(f"P[@Name='{n}']")
    if q is None:
        q=ET.Element('P',Name=n)
        children=list(b)
        idx=next((i for i,k in enumerate(children) if k.tag in ('Port','PortProperties','System','Block','Line','Branch')),len(children))
        b.insert(idx,q)
    q.text=str(v)

def numbers(x):
    return list(map(int,re.findall(r'-?\d+',str(x))))

def coord(x,y,w=70,h=32):
    return [int(x),int(y),int(x+w),int(y+h)]

def box(v):return numbers(prop(v,'Position'))
def sid(b):return b.get('SID')
def bt(b):return b.get('BlockType')
def create(typ,name,i,pos,**kwargs):
    b=ET.Element('Block',BlockType=typ,Name=name,SID=str(i))
    put(b,'Position',pos)
    put(b,'ZOrder',i)
    for k,v in kwargs.items():put(b,k,v)
    return b

def ports(b,ni,no):
    p=b.find('PortCounts')
    if p is None:
        p=ET.Element('PortCounts');b.insert(0,p)
    for k,v in [('in',ni),('out',no)]:
        if v:p.set(k,str(v))
        elif k in p.attrib:del p.attrib[k]
    return b

def xml(e):
    ET.indent(e,space='  ')
    return ET.tostring(e,encoding='utf-8',xml_declaration=True)

def index(expr,row,col=None):
    # 仅改变系数读取方式。即使某一冻结标定值为零，也不据此删减项。
    if expr in ('[0 0]','[0;0]') or expr.startswith('zeros('):return '0'
    args=str(row) if col is None else f'{row},{col}'
    if re.fullmatch(r'[a-zA-Z]\w*(?:\.[a-zA-Z]\w*)*',expr):return f'{expr}({args})'
    if expr=='c.forceScale*c.drive':return f'c.forceScale*c.drive({args})'
    if expr=='2/c.n*c.detect':return f'2/c.n*c.detect({args})'
    if expr.endswith('/c.cvOutputGain'):return f'{expr.split("/")[0]}({args})/c.cvOutputGain'
    return "subsref(("+expr+"),substruct('()',{"+args+"}))"

def endpoint(s,p=1):return (str(s),p)
def flatten(lengths):
    return [(i,k) for i,v in enumerate(lengths,1) for k in range(v)]

class Diagram:
    def __init__(self,src,shape):
        with zipfile.ZipFile(src) as z:self.parts={n:z.read(n) for n in z.namelist()}
        self.systems={Path(n).stem:ET.fromstring(body) for n,body in self.parts.items() if n.startswith('simulink/systems/system_') and n.endswith('.xml')}
        self.width=json.loads(Path(shape).read_bytes())
        self.high=max([int(prop(self.systems['system_root'],'SIDHighWatermark','0'))]+[int(sid(x)) for s in self.systems.values() for x in s.findall('Block')])
        self.logs={}
        self.instrument={}
        self.newchildren=defaultdict(list)
        self.touched=set()
    def fresh(self):
        self.high+=1
        return str(self.high)
    def shape(self,b):
        v=self.width['s'+sid(b)]
        return numbers(v['I']),numbers(v['O']),v.get('d',[])
    def link(self,system,edges):
        # 将一条源信号的多路扇出保留为同一连线上的分支。
        grouped=defaultdict(list)
        for d,s in edges.items():
            grouped[s].append(d)
        blocks={sid(b):b for b in system.findall('Block')}
        line_id=0
        def center(v,k,direction):
            b=blocks[v];x,y,r,t=box(b)
            q=b.find('PortCounts')
            n=int(q.get(direction,'1')) if q is not None else 1
            return (r if direction=='out' else x,round(y+(k-.5)*(t-y)/max(n,k)))
        for (s,p),dest in grouped.items():
            line_id+=1
            line=ET.SubElement(system,'Line')
            put(line,'ZOrder',line_id);put(line,'Src',f'{s}#out:{p}')
            x,y=center(s,p,'out')
            if len(dest)>1:
                put(line,'Points','[12, 0]');x+=12
            for (t,k) in dest:
                obj=line
                if len(dest)>1:
                    line_id+=1
                    obj=ET.SubElement(line,'Branch');put(obj,'ZOrder',line_id)
                if isinstance(k,str):
                    put(obj,'Dst',f'{t}#{k}');continue
                a,b=center(t,k,'in')
                if b!=y:
                    if a-x>35:
                        dx=round((a-x)*.45)
                        put(obj,'Points',f'[{dx}, 0; 0, {b-y}]')
                    else:
                        put(obj,'Points',f'[13, 0; 0, -32; {a-x-26}, 0; 0, {b-y+32}]')
                put(obj,'Dst',f'{t}#in:{k}')

    def matrix(self,name,n,m,expr,dynamic=False,dot=False):
        # 生成持有 n 个输入和 m 个输出的可展开普通子系统。
        # 每个输出各自用增益乘加；变速时用按工况查值的标量直接表。
        sy=ET.Element('System')
        self.systems[name]=sy; self.touched.add(name)
        put(sy,'Location',[50,50,1260,840]);put(sy,'ZoomFactor','FitSystem')
        edges={}
        def add(typ,label,pos,**kw):
            v=create(typ,label,self.fresh(),pos,**kw)
            sy.append(v);return v
        def feed(target,port,source):
            edges[(sid(target),port)]=(sid(source),1)
        step=72 if dynamic else 52
        step=min(step,29400//((n+1)*m))
        inputs=[]
        for k in range(n):
            inputs.append(add('Inport',f'x{k+1:02}',coord(35,75+k*step,35,14),Port=k+1))
        if dynamic:
            level=add('Inport','Speed index',coord(35,12,35,14),Port=n+1)
            idx=add('Bias','Zero based',coord(130,5,60,28),Bias='-1');feed(idx,1,level)
        if dot:
            other=[add('Inport',f'z{k+1:02}',coord(35,96+k*step,35,14),Port=k+n+1) for k in range(n)]
        for j in range(m):
            base=82+j*(n+1)*step
            if n>1:
                total=ports(add('Sum',f'Add row {j+1:02}',coord(660,base-step//2,30,step*n),Inputs='+'*n,IconShape='rectangular'),n,1)
            for k in range(n):
                y=base+k*step
                if dynamic or dot:
                    if dynamic:
                        tab=expr(j+1,k+1)
                        lut=ports(add('LookupNDDirect',f'K{j+1:02}_{k+1:02}',coord(300,y-28,105,24),NumberOfTableDimensions='1',Table=tab,ShowName='off'),1,1)
                        feed(lut,1,idx)
                    else:lut=other[k]
                    term=ports(add('Product',f'Product {j+1} {k+1}',coord(500,y-14,33,29),Inputs='**',ShowName='off'),2,1)
                    feed(term,1,lut);feed(term,2,inputs[k])
                else:
                    term=add('Gain',f'K{j+1:02}_{k+1:02}',coord(280,y-13,168,26),Gain=index(expr,j+1,k+1),ShowName='off')
                    feed(term,1,inputs[k])
                if n>1:feed(total,k+1,term)
                else:total=term
            out=add('Outport',f'y{j+1:02}',coord(800,base+(n-1)*step//2-7,35,14),Port=j+1)
            feed(out,1,total)
        self.link(sy,edges)

    def expand(self,name,system):
        # 第一遍读取本层通道宽度与旧连线。每个逻辑通道都映射到唯一的新标量源。
        blocks={sid(b):b for b in system.findall('Block')}
        if not any(max(self.shape(b)[0]+self.shape(b)[1]+[0])>1 or bt(b) in ('Mux','Demux','Selector','Reshape') for b in blocks.values()):return
        self.touched.add(name)
        if any(bt(b)=='Product' and prop(b,'Multiplication')=='Matrix(*)' and b.get('Name')=='Advance state' for b in blocks.values()):
            prod=next(b for b in blocks.values() if b.get('Name')=='Advance state')
            const=[b for b in blocks.values() if bt(b)=='Constant']
            ii,oo,_=self.shape(prod)
            if len(const)==1:
                ref=prop(const[0],'Value')
                expr=lambda r,c:f'reshape({ref}({r},{c},:),[],1)'
            else:
                val=[prop(b,'Value') for b in sorted(const,key=lambda v:v.get('Name'))]
                assert len(val)==3,val
                expr=lambda r,c:'['+';'.join(f'{v}({r},{c})' for v in val)+']'
            self.matrix(name,ii[1],oo[0],expr,dynamic=True)
            return
        original={};special=[]
        for ln in system.findall('Line'):
            a,o=prop(ln,'Src').split('#out:');o=int(o)
            for node in ln.iter('P'):
                if node.get('Name')!='Dst':continue
                b,ref=node.text.split('#')
                if ref.startswith('in:'):
                    k=int(ref[3:])
                    assert (b,k) not in original
                    original[b,k]=(a,o)
                else:special.append(((b,ref),(a,o)))
        sources={};links={};aliases={}
        newblocks=[]
        def src(t,i=1,k=0):
            a,o=original[t,i];return a,o,k
        numbers_for_ports={}
        for kind in ('Inport','Outport'):
            count=0
            for t,b in sorted(blocks.items(),key=lambda x:int(prop(x[1],'Port','1'))):
                if bt(b)==kind:
                    numbers_for_ports[t]=count
                    ii,oo,_=self.shape(b);count+=sum(ii+oo)
        remove=set()
        for t,b in blocks.items():
            if bt(b)=='Selector' and self.shape(b)[0][0]>1 and 'port' in prop(b,'IndexOptions'):
                remove.add(original[t,1][0])
        for t,b in blocks.items():
            if t in remove:continue
            ii,oo,dim=self.shape(b)
            typ=bt(b);label=b.get('Name');x,y,u,v=box(b)
            if typ in ('Mux','Demux','Reshape'):
                assert sum(ii)==sum(oo)
                for (i,k),(o,j) in zip(flatten(ii),flatten(oo)):
                    aliases[t,o,j]=src(t,i,k)
                continue
            if typ=='Selector':
                if 'port' in prop(b,'IndexOptions'):
                    value=prop(blocks[original[t,1][0]],'Value')
                    assert len(ii)==2 and oo==[1] and ii[1]==1
                    bias=create('Bias','Level index from zero',self.fresh(),coord(x-125,y,68,30),Bias='-1')
                    lut=ports(create('LookupNDDirect',label,t,coord(x,y,105,40),NumberOfTableDimensions='1',Table=value),1,1)
                    newblocks.extend([bias,lut])
                    links[sid(bias),1]=src(t,2);sources[sid(bias),1,0]=(sid(bias),1)
                    links[t,1]=(sid(bias),1,0);sources[t,1,0]=(t,1)
                else:
                    args=numbers(prop(b,'Indices'))
                    if ':' in prop(b,'Indices'):args=list(range(args[0],args[1]+1))
                    assert len(args)==oo[0]
                    for j,k in enumerate(args):aliases[t,1,j]=src(t,1,k-1)
                continue
            if typ in ('SubSystem','Scope'):
                if max(ii+oo+[0])>1:
                    ports(b,sum(ii),sum(oo))
                    if typ=='Scope':put(b,'NumInputPorts',sum(ii))
                    put(b,'Position',coord(x,y,max(130,u-x),max(v-y,max(sum(ii),sum(oo))*23)))
                newblocks.append(b)
                for j,(i,k) in enumerate(flatten(ii),1):links[t,j]=src(t,i,k)
                for j,(i,k) in enumerate(flatten(oo),1):sources[t,i,k]=(t,j)
                continue
            if (typ=='Gain' and math.prod(dim)>1) or typ=='DotProduct':
                dot=typ=='DotProduct'
                n,m=ii[0],oo[0]
                if not dot:assert dim==[m,n],(label,dim,ii,oo)
                ref='system_'+t
                self.matrix(ref,n,m,prop(b,'Gain'),dot=dot)
                self.newchildren[name].append(ref)
                u=ports(create('SubSystem',label,t,coord(x,y,138,max(63,24*max(sum(ii),m))),ContentPreviewEnabled='on'),sum(ii),m)
                ET.SubElement(u,'System',Ref=ref)
                newblocks.append(u)
                for j,(i,k) in enumerate(flatten(ii),1):links[t,j]=src(t,i,k)
                for k in range(m):sources[t,1,k]=(t,k+1)
                continue
            # 其余块按通道复制，宽度为1的输入保持原扇出。参数矩阵只在离线取系数。
            length=max(ii+oo+[1])
            if length>1:
                assert len(oo)<=1 and all(bw in (length,1) for bw in ii+oo), (label,ii,oo)
                assert typ in ('Inport','Outport','ToWorkspace','FromWorkspace','Gain','Bias','Product','Sum','Switch','UnitDelay','Constant','Delay','Terminator','RelationalOperator','Rounding','Saturate','Logic','DataTypeConversion','ZeroOrderHold','Math','Abs','Signum','Sqrt','Trigonometry','DiscreteFilter','DiscreteFir'), (typ,label)
                if typ=='ToWorkspace':self.logs[prop(b,'VariableName')]=length
            for k in range(length):
                copy=deepcopy(b)
                a=self.fresh() if k else t
                copy.set('SID',a)
                if typ=='Gain':
                    for q in copy.findall("P[@Name='Multiplication']"):copy.remove(q)
                if typ in ('Inport','Outport'):
                    put(copy,'Port',numbers_for_ports[t]+1+k)
                    if prop(b,'PortDimensions'):put(copy,'PortDimensions','1')
                if length>1:
                    copy.set('Name',f'{label} {k+1:02d}')
                    put(copy,'Position',coord(x,y+k*(max(24,v-y)+38),max(u-x,64),v-y))
                    if typ in ('UnitDelay','Delay','Constant') and math.prod(dim)>1:
                        key='Value' if typ=='Constant' else 'InitialCondition'
                        put(copy,key,index(prop(b,key),k+1))
                    if typ=='ToWorkspace':
                        put(copy,'VariableName',prop(b,'VariableName')+f'__{k+1:02d}')
                    if typ=='FromWorkspace':
                        put(copy,'VariableName',prop(b,'VariableName')+f'(:,[1 {k+2}])')
                    for p in copy.findall('PortProperties'):copy.remove(p)
                newblocks.append(copy)
                for i,vv in enumerate(ii,1):links[a,i]=src(t,i,k if vv>1 else 0)
                for o,vv in enumerate(oo,1):sources[t,o,k]=(a,o)
        for dst,(a,i) in special:links[dst]=(a,i,0)
        def resolve(end):
            visited=set()
            while end in aliases:
                assert end not in visited
                visited.add(end);end=aliases[end]
            return sources[end]
        graph={k:resolve(end) for k,end in links.items()}
        # 观测点也逐路展开。SDI 用独立端口，不能沿用原来的向量端口序号。
        lookup={sid(b):b for b in newblocks}
        for t,b in blocks.items():
            for tag in b.findall("PortProperties/Port[@Type='out']"):
                key=prop(tag,'DataLoggingName')
                if not key:continue
                port=int(tag.get('Index'))
                count=self.shape(b)[1][port-1]
                data=[]
                for k in range(count):
                    a,o=resolve((t,port,k))
                    dest=lookup[a]
                    mark=deepcopy(tag);mark.set('Index',str(o))
                    if count>1:put(mark,'DataLoggingName',f'{key}__{k+1:02d}')
                    data.append((dest,mark))
                self.instrument[t,port]=data
        if self.instrument:
            for b in newblocks:
                for props in b.findall('PortProperties'):
                    for tag in list(props):
                        if prop(tag,'DataLoggingName'):props.remove(tag)
                    if not len(props):b.remove(props)
        for x in list(system):
            if x.tag in ('Block','Line'):system.remove(x)
        self.layout(newblocks)
        put(system,'ZoomFactor','FitSystem')
        system.extend(newblocks)
        self.link(system,graph)

    def layout(self,items):
        # 保留主链方向及原来的功能分组，在同一列纵向排开新增标量引脚。
        placed=[]
        for b in sorted(items,key=lambda v: (box(v)[1],box(v)[0])):
            x,y,u,v=box(b);w=u-x;h=v-y
            if bt(b) in ('ToWorkspace','FromWorkspace'):w=max(w,130)
            x=round(x*1.35);y=round(y*1.25)
            overlap=True
            while overlap:
                overlap=False
                for left,top,right,bottom in placed:
                    if x+w+50<left or x>right+50 or y+h+35<top or y>bottom+35:continue
                    y=bottom+48;overlap=True
            placed.append(coord(x,y,w,h))
            put(b,'Position',placed[-1])

    def restore_instruments(self):
        if not self.instrument:return
        diagram=ET.fromstring(self.parts['simulink/blockdiagram.xml'])
        base=diagram.find(".//Object[@PropName='InstrumentedSignals']/Array")
        if base is None:return
        for row in list(base):
            def field(x,key):return x.find(f"Field[@Name='{key}']")
            pair=(field(row,'SID_').text,int(float(field(row,'OutputPortIndex_').text)))
            if pair not in self.instrument:continue
            prefix=field(row,'BlockPath_').text.rpartition('/')[0]
            base.remove(row)
            for k,(b,port) in enumerate(self.instrument[pair]):
                props=b.find('PortProperties')
                if props is None:
                    props=ET.Element('PortProperties')
                    refs=b.find('System')
                    b.insert(list(b).index(refs) if refs is not None else len(b),props)
                props.append(port)
                item=deepcopy(row)
                field(item,'BlockPath_').text=(prefix+'/' if prefix else '')+b.get('Name')
                field(item,'SID_').text=sid(b)
                field(item,'OutputPortIndex_').text=port.get('Index')+'.0'
                if k:field(item,'UUID').text=str(uuid.uuid5(uuid.NAMESPACE_URL,field(item,'UUID').text+':'+str(k)))
                base.append(item)
        base.set('Dimension',f'{len(base)}*1')
        self.parts['simulink/blockdiagram.xml']=xml(diagram)
    def save(self,dest):
        for name,sys in list(self.systems.items()):self.expand(name,sys)
        self.restore_instruments()
        put(self.systems['system_root'],'SIDHighWatermark',self.high)
        for name in self.touched|{'system_root'}:
            self.parts['simulink/systems/'+name+'.xml']=xml(self.systems[name])
        # SLX 内部每个子系统保留独立引用，模型无需额外库文件。
        ns='http://schemas.openxmlformats.org/package/2006/relationships'
        ET.register_namespace('',ns)
        for name,children in self.newchildren.items():
            rel='simulink/systems/_rels/'+name+'.xml.rels'
            root=ET.fromstring(self.parts[rel]) if rel in self.parts else ET.Element('{'+ns+'}Relationships')
            for ref in children:
                ET.SubElement(root,'{'+ns+'}Relationship',Id=ref,Target=ref+'.xml',Type='http://schemas.mathworks.com/simulink/2010/relationships/system')
            self.parts[rel]=xml(root)
        iface='simulink/graphicalInterface.json'
        if iface in self.parts:
            data=json.loads(self.parts[iface]);g=data['GraphicalInterface']
            for kind,key in [('Inport','RootInports'),('Outport','RootOutports')]:
                ports0=sorted([v for v in self.systems['system_root'].findall('Block') if bt(v)==kind],key=lambda v:int(prop(v,'Port','1')))
                if key in g and len(g[key])!=len(ports0):
                    entries=[]
                    for b in ports0:
                        item=deepcopy(g[key][0]);item['Name']=b.get('Name')
                        if 'DimensionsExpr' in item:item['DimensionsExpr']='[1]'
                        entries.append(item)
                    g[key]=entries
            self.parts[iface]=json.dumps(data,ensure_ascii=False).encode('utf-8')
        Path(dest).parent.mkdir(exist_ok=True,parents=True)
        with zipfile.ZipFile(dest,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=3) as z:
            for n,data in self.parts.items():z.writestr(n,data)
        return self.logs

def convert(src,dest,shape):
    if Path(src).resolve()==Path(dest).resolve():raise ValueError('源文件与输出文件必须分离')
    return Diagram(src,shape).save(dest)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('source',type=Path)
    parser.add_argument('dest',type=Path)
    parser.add_argument('width',type=Path)
    parser.add_argument('--match',default='.*')
    parser.add_argument('--list',type=Path,default=Path(__file__).with_name('models82.lst'))
    args=parser.parse_args()
    for f in args.list.read_text(encoding='utf8').splitlines():
        if not f or not re.search(args.match,f):continue
        print(f,flush=True)
        convert(args.source/f,args.dest/f,args.width/(Path(f).stem+'.json'))
