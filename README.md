# Cat Tower

[Play Cat Tower in your browser](https://alexcatdad.github.io/cat-tower-game/)

Your kitten wakes up at the top of a shaking tower. Reclaim five floors across 25 waves. When you clear a floor, your defenders return to storage for free with their upgrades intact.

## Development

Use Godot 4.7.2, just and Python 3.11 or newer. Run `just verify 4` for the headless checks. With the matching Godot web export templates installed, run `just package-web` and serve `build/web` over HTTP.

The web build caches the game pack and WebAssembly in browsers that support Cache Storage on HTTPS or localhost. Repeat visits can reuse the downloads, and updates fetch any files whose contents changed.

The browser release has telemetry disabled.

[Godot license](https://godotengine.org/license/) · [Nunito license](art/brand/OFL.txt)
