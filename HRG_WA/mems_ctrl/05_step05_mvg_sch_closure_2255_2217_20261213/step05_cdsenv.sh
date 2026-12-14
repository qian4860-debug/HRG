#!/bin/bash
# step05_cdsenv.sh -- Durable Cadence IC618 environment (B3 / E0 hardened)
# Auto-mirrored to /tmp/cdsenv.sh by run_step05_closure.sh so /tmp sweeps never break OA/SKILL!
export CADHOME=/opt/cadence
export CDS=$CADHOME/IC618
export CDSDIR=$CDS
export CDSHOME=$CDS
export CADENCE_DIR=$CDS
export CDS_INST_DIR=$CDS
export CDS_ROOT=$CDS
export CDSROOT=$CDS
export CDS_LIC_FILE=$CDS/share/license/license.dat
export CDS_LIC_ONLY=1
export CDS_AUTO_64BIT=ALL
export CDS_Netlisting_Mode=Analog
export CDS_LOAD_ENV=CWD
export OA_UNSUPPORTED_PLAT=linux_rhel50_gcc48x
export SYSTEM_CDS_LIB_DIR=$CDS/share/cdssetup
export LANG=C
export DBH_1830AN18BA_HOME=/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0
export PATH=$CDS/tools/dfII/bin:$CDS/tools/plot/bin:$PATH
