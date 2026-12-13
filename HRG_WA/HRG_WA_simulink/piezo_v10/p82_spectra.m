function p82_spectra(mdl,kind)
% 保留各版本原来的 X 通道频谱仪，直接接标量输出，观察支路不回写。
if strcmp(kind,'e') || endsWith(mdl,'port_bench') || ...
        getSimulinkBlockHandle([mdl '/ADC_Interface/Spectrum_ADC'])>0
    return
end
load_system('dspsnks4');
dc=[mdl '/Digital_Control_and_DAC'];
tap([mdl '/ADC_Interface'],'ADC/1','ADC',[732 331 902 381]);
if strcmp(kind,'p10')
    tap([mdl '/Piezo_Head_and_Circuits'],'Drive_Electronics/1','Driver',[1545 584 1715 634]);
    add_block('simulink/Sinks/Scope',[dc '/Scope_PLL_Amplitude_Sat'],'NumInputPorts','3',...
        'Position',[1092 505 1175 583]);
    for j=1:3
        add_line(dc,sprintf('Validated_Kernel/%d',6+j),...
            sprintf('Scope_PLL_Amplitude_Sat/%d',j),'autorouting','on');
    end
else
    tap(dc,'Validated_Kernel/1','DAC',[678 19 848 69]);
end
end
function tap(parent,source,label,pos)
name=['Spectrum_' label];
add_block(sprintf('dspsnks4/Spectrum\nAnalyzer'),[parent '/' name],...
    'OpenAtSimulationStart','off','SampleRateSource','Property','SampleRate','1/p.Ts',...
    'SpectrumUnits','dBV','Position',pos);
add_line(parent,source,[name '/1'],'autorouting','on');
end
