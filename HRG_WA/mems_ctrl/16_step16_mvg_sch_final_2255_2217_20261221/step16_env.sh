#!/bin/bash
# step16_env.sh -- Durable Spectre 21.1 + IC618 SLES12 library environment (B3 / B5 / E0 hardened)
STEP16_ENV_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ ! -f /tmp/cdsenv.sh ] && [ -f "${STEP16_ENV_DIR}/step16_cdsenv.sh" ]; then
  cp -f "${STEP16_ENV_DIR}/step16_cdsenv.sh" /tmp/cdsenv.sh 2>/dev/null || true
fi
if [ -f "${STEP16_ENV_DIR}/step16_cdsenv.sh" ]; then
  # shellcheck disable=SC1091
  source "${STEP16_ENV_DIR}/step16_cdsenv.sh"
elif [ -f /tmp/cdsenv.sh ]; then
  # shellcheck disable=SC1091
  source /tmp/cdsenv.sh
fi
export PATH=/opt/cadence/SPECTRE211/tools/bin:$PATH
export LD_LIBRARY_PATH=/opt/cadence/SPECTRE211/tools.lnx86/lib/64bit/SuSE/SLES12:/opt/cadence/SPECTRE211/tools.lnx86/lib/64bit:/opt/cadence/SPECTRE211/tools.lnx86/lib:/opt/cadence/IC618/tools.lnx86/lib/64bit${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}
