#!/bin/sh
# Run from the checkout root after moon update. Keep the CI and local lists identical.
set -eu
export PYTHONDONTWRITEBYTECODE=1
case "${1:-standard}" in
  images)
    set -x
    python3 scripts/sections_test.py --images
    python3 scripts/observation_test.py
    python3 scripts/delivery_test.py --observe
    python3 scripts/creator_test.py --observe
    python3 scripts/inspection_test.py
    python3 scripts/options_test.py --images
    exit 0 ;;
  core|standard) ;;
  *) echo "usage: sh scripts/verify.sh [core|standard|images]" >&2; exit 2 ;;
esac

set -x
moon fmt --check
moon check --target native --deny-warn
moon test --target native
moon test
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
"$forge" list 双砖
for id in brick tile grass tree wall pave roof scatter; do
  "$forge" show "forge/$id@1.0.0" --example > "$scratch/$id.json"
  "$forge" check "$scratch/$id.json"
done
for id in brick@1.2.0 tile@1.1.0 tree@1.1.0 tree@1.2.0 tree@1.3.0 tree@1.4.0 tree@1.5.0 grass@1.1.0 rock@1; do
  "$forge" show "forge/$id" --example > "$scratch/$id.json"
  "$forge" check "$scratch/$id.json"
done
"$forge" check examples/versions/seeded.json
for recipe in trees trees-upgraded; do
  "$forge" build "examples/versions/$recipe.json" "$scratch/$recipe"
  "$forge" freeze "examples/versions/$recipe.json" > "$scratch/$recipe.json"
  "$forge" build "$scratch/$recipe.json" "$scratch/$recipe-replay"
  for file in layout.json scene.obj; do
    cmp "$scratch/$recipe/$file" "$scratch/$recipe-replay/$file"
  done
done
"$forge" build examples/courtyard.json "$scratch/yard"
"$forge" yard 7.2 > "$scratch/wide.json"
"$forge" build "$scratch/wide.json" "$scratch/wide"
"$forge" layout examples/vegetation-external.json "$scratch/external"
"$forge" land --example > "$scratch/plan.json"
"$forge" world-plan "$scratch/plan.json" "$scratch/map" --snapshot
test -s "$scratch/map/topology.json"
test -s "$scratch/yard/scene.obj"
test -s "$scratch/wide/layout.json"
if [ "${1:-standard}" = core ]; then exit 0; fi

python3 scripts/acceptance.py
python3 scripts/seed_test.py
python3 scripts/discovery.py
python3 scripts/search_test.py
python3 scripts/entry_test.py
python3 scripts/sections_test.py
python3 scripts/locate_test.py
python3 scripts/guide_test.py
python3 scripts/edit_test.py
python3 scripts/accept_test.py
python3 scripts/brief_test.py
python3 scripts/child_keep_test.py
python3 scripts/sweep_test.py
python3 scripts/mount_test.py
python3 scripts/surface_test.py
python3 scripts/style_test.py
python3 scripts/detail_test.py
python3 scripts/creator_test.py
python3 scripts/reuse_test.py
python3 scripts/handoff_test.py
python3 scripts/world_keep_test.py
python3 scripts/adopt_test.py
python3 scripts/slots_test.py
python3 scripts/world_plan_test.py
python3 scripts/grid_test.py
python3 scripts/field_test.py
python3 scripts/land_test.py
python3 scripts/intent_test.py
python3 scripts/road_test.py
python3 scripts/method_test.py
python3 scripts/atlas_test.py
python3 scripts/atlas_pack_test.py
python3 scripts/delivery_test.py
python3 scripts/tile_test.py
python3 scripts/drift_test.py
python3 scripts/preserve_test.py
python3 studies/transfer/scene.py
python3 scripts/refinement.py
python3 scripts/focus.py
python3 scripts/scope_test.py
python3 scripts/shared_test.py
python3 scripts/review.py
python3 scripts/options_test.py
python3 scripts/scenes.py
python3 studies/tide/make.py
python3 scripts/batch_test.py --tide out/tide
python3 scripts/layers_test.py
python3 studies/tide/check.py
python3 scripts/reuse_town.py
python3 scripts/set_cost.py --repeat 1
python3 studies/transfer/check.py --with-town
python3 scripts/journey/test_notes.py out/tide/story.json
