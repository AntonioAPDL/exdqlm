#!/usr/bin/env bash
# Usage: bash scripts/development/validation.sh OUT EVIDENCE [quick|full] [workers]
# Run inside the development checkout with its tested build installed.
set -euo pipefail
cd "$(dirname "$0")/../.."
s=scripts/development
out=${1:?Provide a new output directory}
src=${2:?Provide the unmodified evidence directory from the handoff}
mode=${3:-quick}
workers=${4:-2}
[[ "$mode" == full || "$mode" == quick ]] && [[ "$workers" =~ ^[1-9][0-9]*$ ]] || exit 2
[[ -f "$src/DESN/provenance.csv" && -f "$src/V11/main.rds" && -f "$src/V05/archived.csv" ]]
[[ ! -e "$out" ]] || { echo "Choose a new output directory" >&2; exit 1; }
mkdir -p "$out"/{V01,V02,V03,V04,V05,V06,V08,V09,V10,V11,recursive}
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 MKL_NUM_THREADS=1
exec > >(tee "$out/validation.log") 2>&1
run() { printf '\n%s  %s\n' "$(date -u +%FT%TZ)" "$*"; Rscript --vanilla "$s/$1.R" "${@:2}"; }
Rscript --vanilla -e 'library(exdqlm); stopifnot(as.character(packageVersion("exdqlm"))=="1.1.2.9000");print(find.package("exdqlm"));sessionInfo()'
if git rev-parse --is-inside-work-tree 2>/dev/null; then git log -1 --oneline; fi
run api compare "$src/V11/main.rds" "$out/V11/api.csv"
run legacy r006 "$src/V11/legacy-main.rds"
run legacy write "$out/V11/r006.rds"
run legacy compare "$out/V11/r006.rds"
run v01_identities "$out/V01/identities.csv"
run v02_grid "$out/V02"
python3 "$s/v02_convolution.py" "$out/V02"
run v04_grid "$out/V04"
run v04_refcheck "$out/V04"
run v10_resume "$out/V10"
run desn_replay "$src/DESN/frozen.csv.gz" "$out/V11/replay.csv"
run v11_desn "$src/DESN" "$out/DESN"
run v06_examples "$out/V06"
if [[ "$mode" == quick ]]; then echo 'Completed quick validation'; exit 0; fi
for i in {0..4}; do run extended "$i"; done
run v03_reference "$out/V03" "$workers"
for fam in AL exAL; do run v03_sbc "$out/V08" "$fam" 100 1000; done
run oracle_elbo "$out/V04" quick
run v04_sparse "$out/V04"
run oracle_quadrature "$out/V04" standard
run refine "$out/V04"
cp "$src/V05/archived.csv" "$out/V05/"
for name in v05_panel v05_audit v05_multistart_check v05_replay; do run "$name" "$out/V05"; done
run v05_replay "$out/V05" successes
run v05_chains "$out/V05" 8000
run v05_chains "$out/V05/extended" 16000
run v05_compare "$out/V05"
run v05_compare "$out/V05" extended
for study in models controls; do run v06_screen "$out/V06" "$workers" 12 "$study"; done
run v06_sparse "$out/V06"
run v07_summary "$out/V06"
run v06_screen "$out/V06/verification" "$workers" 12 verify
run v07_verify "$out/V06"
for law in median_AL tail_t5; do
  run v08_regression "$out/V08" "$law" 1000 999
  run v08_verify "$out/V08" "$law" 8000
  run v08_regression "$out/V08" "$law" 1500 999 1001
done
run v08_summary "$out/V08"
for script in v08_joint v08_joint_replay; do run "$script" "$out/V08/joint" "$((workers>2 ? 2 : workers))"; done
run v09states "$out/V09"
run v09blocks "$out/V09" 1000 399
run v09rolling "$out/V09" 20 "$workers"
run v09summary "$out/V09"
run cpp_benchmark "$out/V10" quick
for n in 100 1000 10000 100000; do
  for backend in cpp R; do run v10_profile "$out/V10" "$n" "$backend"; done
  if ((n>=1000)); then run v10_grids "$out/V10" "$n"; fi
done
run v11_recursive "$out/recursive" "$workers"
run v11_summary "$out/recursive"
echo 'Completed study execution. Inspect retained failures and uncertainty in each panel.'
