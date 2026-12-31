# Valdenburg vegetation library

Editable source: Valdenburg-Vegetation.blend (separate source archive).
Original authored curved tapering trunk, exposed root geometry, branching skeleton,
twig meshes, randomly oriented botanical-card sprays, spatial grass clumps.
Oak (broad spreading habit) and linden-style broadleaf (taller habit) have distinct branch structure
and separate cutout foliage. The precise linden leaf species is not verified: its atlas
is adapted from a broadleaf photo set, not botanically certified linden.
The first district has 8 trees, 10 small shrub clusters, and 434 grass/low-herb
instances in 14 spatial MultiMesh chunks, based on fixed seeded clusters at
foundation margins rather than in doorways or the central pedestrian route.
Two accessible tree trunks have simple static collision; other trees are scenic.

| Asset | LOD0 tris | LOD1 tris | Shared materials |
| -- | --: | --: | -- |
| Oak | 8,204 | 2,756 | bark + botanical |
| Linden-style broadleaf | 8,204 | 2,756 | bark + botanical |
| Shrub | 540 | 360 | bark + botanical |
| Grass/low herbs | 6 | instance-count LOD | botanical |

Shared cutout atlas: 1024 x 1024 RGBA, source photos laid out along original
sprig paths, alpha cutout 0.37. Leaves/grass animation is rooted vertex motion
with stronger gusts at greater current cloudiness; branch trunks and roots static.
Shader updates every .35 s, GPU TIME for continuous motion; no per-instance scripts.
Distance LOD with hysteresis; Low and far scenery use LOD1; grass counts scale
23/58/87/100%; canopy shadows near camera and High/Ultra only.
No physical wind simulation or billboard third LOD in this first district.
No vertex COLOR_0 exported in GLB; grass uses bounded Godot MultiMesh colors only.

## Sources and licenses

All geometry, placement logic, atlas arrangement and raster grass blade geometry
are authored for this project. Base photographs below are CC0; unmodified
downloaded files in source archive. Runtime bark ORM adapts R=AO/G=roughness/B=0.
No outside network fetch in gameplay.

* Tree Bark 03, Rob Tuytel, Poly Haven (CC0):
  https://polyhaven.com/a/tree_bark_03
  Sources: 1K JPG diffuse, normal GL, roughness, AO; optimized JPEG exports.
* Leaf Set 016 (Spring oak), ambientCG (CC0):
  https://ambientcg.com/view?id=LeafSet016
  Source color and opacity, surface photogrammetry.
* Leaf Set 023 (green broadleaf), ambientCG (CC0):
  https://ambientcg.com/view?id=LeafSet023
  Source color and opacity, surface photogrammetry.
* Leaf Set 026 (low herb leaves), ambientCG (CC0):
  https://ambientcg.com/view?id=LeafSet026
  Source color and opacity, photogrammetry/photometric surface set.
* Licenses: https://polyhaven.com/license and https://ambientcg.com/index.php#license

## Integration

```gdscript
const Vegetation = preload("res://assets/environment/vegetation/vegetation.gd")
var vegetation = Vegetation.new()
add_child(vegetation)
vegetation.build(Callable(terrain, "height_at")) # optional (x,z)->height meters
vegetation.apply_quality(start_quality)
# in world.tick_lighting:
vegetation.tick_wind(light_director.get_weather(), camera_position,delta)
# world.apply_quality:
vegetation.apply_quality(level)
```

Omit height query only for the existing flat ground (fallback 0.0 m). Heights
otherwise follow terrain query. Vegetation asset roots are placed at terrain
minus 0.025 m to conceal tiny base seams. Parent terrain owns all gameplay
collision. Tree AABB and canopy overlap outside paths remain visual checks.
Tested Godot 4.8 headless import and four qualities with 18 woody models, every
LOD exactly one visible, all canopy shader assignments and 434 multimesh tufts
(VEG_TEST_RESULT 0). No measured target-PC FPS or independent GPU visual proof:
integration screenshots and performance diagnostics are the root game build.
