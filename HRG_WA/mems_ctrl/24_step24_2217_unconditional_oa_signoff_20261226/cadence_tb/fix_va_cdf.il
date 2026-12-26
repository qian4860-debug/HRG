
procedure(s23FixVaCdf(libName cellName termList paramDefs)
  let((dd cdf si)
    dd = ddGetObj(libName cellName)
    cdf = cdfGetBaseCellCDF(dd)
    when(!cdf cdf = cdfCreateBaseCellCDF(dd))
    foreach(pd paramDefs
      let((pnm pval p)
        pnm = car(pd) pval = cadr(pd)
        p = cdfFindParamByName(cdf pnm)
        if(p then p~>defValue = pval
        else cdfCreateParam(cdf ?name pnm ?type "string" ?defValue pval ?prompt pnm ?parseAsNumber "no" ?parseAsCEL "yes"))
      )
    )
    si = list(nil
      'spectre list(nil
        'modelParamExprList nil
        'optParamExprList nil
        'otherParameters nil
        'instParameters mapcar('car paramDefs)
        'termOrder termList
        'componentName cellName
        'netlistProcedure nil
      )
    )
    cdf~>simInfo = si
    cdfSaveCDF(cdf)
    printf("FIXED_VA_CDF %s/%s terms=%d\n" libName cellName length(termList))
  )
)
s23FixVaCdf("mypipe_tb_sch" "va_xtor_bus_capture_v2"
  list("clk1" "ain_p" "ain_n" "vres_p" "vres_n" "d13" "d12" "d11" "d10" "b11" "b10" "b9" "b8" "b7" "b6" "b5" "b4" "b3" "b2" "b1" "b0" "done" "aux_node" "gnd")
  list(list("out_file" "\"adc2255_tb.csv\"") list("v_th" "0.900") list("skip_first" "24")))
s23FixVaCdf("mypipe_tb_sch" "va_2217_bus_capture_v2"
  list("clk_s" "pre_rst" "ainp" "ainn" "s1p" "s1n" "t1" "t2" "t3" "t4" "t5" "t6" "t7" "t8" "t9" "t10" "t11" "t12" "t13" "t14" "t15" "b13" "b12" "b11" "b10" "b9" "b8" "b7" "b6" "b5" "b4" "b3" "b2" "b1" "b0" "done_in" "gnd")
  list(list("out_file" "\"adc2217_tb.csv\"") list("t_start" "600e-9")))
exit()
