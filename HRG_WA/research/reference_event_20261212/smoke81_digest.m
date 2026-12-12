function sha=smoke81_digest(filename)
% SHA-256 覆盖物理源文件或小端双精度波形的原始字节。
fd=fopen(filename,'rb'); assert(fd>=0,'无法读取 %s',filename);
endFile=onCleanup(@()fclose(fd)); %#ok<NASGU>
md=java.security.MessageDigest.getInstance('SHA-256');
md.update(fread(fd,inf,'*uint8'));
sha=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2).',1,[]));
end
