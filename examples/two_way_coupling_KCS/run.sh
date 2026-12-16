#!/usr/bin/env bash

cd -- "$(dirname -- "${BASH_SOURCE[0]}")" || exit 1

if [[ ${WM_PROJECT_VERSION:-} != v2512 && ${WM_PROJECT_VERSION:-} != 2512 ]]; then
    source "${KCS_OPENFOAM_BASHRC:-/usr/lib/openfoam/openfoam2512/etc/bashrc}" || exit 1
fi
set -euo pipefail

exec 9> .run.lock
flock -n 9 || { echo "This case is already running." >&2; exit 1; }

if [[ -n $(foamListTimes -noZero) ]] || compgen -G 'processor[0-9]*' > /dev/null; then
    echo "Use a fresh copy of this example to start from 0 s." >&2
    exit 1
fi
if [[ ! -r ../../bin/libehWave.so || ! -x ../../bin/GPLServer ]]; then
    echo "The example needs ../../bin/libehWave.so and ../../bin/GPLServer. See README.md." >&2
    exit 1
fi
ranks=$(foamDictionary -entry numberOfSubdomains -value system/decomposeParDict)
foamDictionary -entry wave1.ipcUrl -set "\"abstract://ehWave-kcs-x6-y3-hos256-$$\"" constant/ehWaveProperties
foamDictionary -entry wave1.logPath -set '"log.hos"' constant/ehWaveProperties

decomposePar > log.decomposePar 2>&1

mpi=(mpirun --bind-to none -np "$ranks")
if (( EUID == 0 )); then
    mpi+=(--allow-run-as-root)
fi
if [[ -n ${KCS_CFD_CPUS:-} ]]; then
    mpi=(taskset -c "$KCS_CFD_CPUS" "${mpi[@]}")
fi
"${mpi[@]}" interFoam -parallel > log.interFoam 2>&1

foamDictionary -entry wave1.logPath -set '"log.hos-reconstruct"' constant/ehWaveProperties
reconstructPar -noZero > log.reconstructPar 2>&1
times=$(foamListTimes -processor -noZero)
while IFS= read -r time; do
    [[ -n $time ]] || continue
    cp "processor0/$time/waveState.bin" "$time/waveState.bin"
done <<< "$times"
