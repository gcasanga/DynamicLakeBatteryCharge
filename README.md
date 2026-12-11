# Battery Charge — DynamicLake Plugin

[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-gcasanga-FFDD00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/gcasanga)

![Compact Live Activity](screenshots/live-activity.png)
![Sneak Peek](screenshots/sneak-peek.png)

Live macOS battery charging indicator for [DynamicLake](https://www.dynamiclake.com) built with the official **JSON Plugin API** (`DynamicLakeKit`). Automatically localizes live text to **English** or **Spanish** based on your macOS system language.

---

## Features (English)

- **Smart Visibility:** Appears **only while actively charging below 100%**. Automatically dismisses when unplugged, paused (e.g., Optimized Battery Charging), or once it reaches 100%.
- **Color-Coded Progress Thresholds:**
  - **0% – 10%:** Red
  - **11% – 60%:** Yellow
  - **61% – 99%:** Green
- **Three Compact Indicator Styles:**
  - **Ring with Percentage** *(default)* — Apple-style circular progress ring with the percentage inside.
  - **Progress Ring** — Clean native circular progress ring.
  - **Percentage** — Animated rolling percentage digits.
- **Full DynamicLake Surface Support:**
  - **Compact Live Activity:** Charging bolt on the left + progress indicator on the right.
  - **Sneak Peek:** Opens briefly on connect (optional) and on hover with estimated time remaining and animated percentage.
  - **Extra Live Activity:** Moves cleanly to the side capsule when another live activity (such as Music) is in front.
  - **Lake & DynaGlance:** Click to expand a full progress bar with estimated time remaining and live charging wattage (`W`).
- **Event-Driven & Lightweight:** Uses macOS `IOKit` power-source notifications (`IOPSNotificationCreateRunLoopSource`) with near-zero CPU usage. Universal binary (`arm64` + `x86_64`).

### Install

1. Download and unzip `BatteryCharge-1.1.0.zip` (or clone this repo and run `./build.sh`).
2. Open **DynamicLake Pro / Playground → Settings → Plugins → Install Local**.
3. Select `BatteryCharge.dynamiclakeplugin`.

### Build from Source

```bash
./build.sh
```

This compiles a universal binary (`arm64` + `x86_64`) into `BatteryCharge.dynamiclakeplugin/battery-charge` and generates a Market-ready archive `dist/BatteryCharge-1.1.0.zip` with its SHA-256 checksum.

---

## Características (Español)

- **Visibilidad inteligente:** Solo se muestra **mientras el Mac está cargando por debajo del 100%**. Desaparece automáticamente al desconectar el cargador o al llegar al 100%.
- **Colores según el nivel de carga:**
  - **0% – 10%:** Rojo
  - **11% – 60%:** Amarillo
  - **61% – 99%:** Verde
- **Tres estilos compactos configurables:**
  - **Anillo con porcentaje** *(por defecto)* — anillo circular con el número centrado en su interior.
  - **Anillo de progreso** — anillo circular nativo.
  - **Porcentaje** — porcentaje numérico animado.
- **Soporte completo de superficies:** `compactLiveActivity`, `sneakPeek` (al conectar y al pasar el cursor), `extraLiveActivity` (cápsula lateral) y `lake` expandible con barra lineal, tiempo restante y vatios (`W`).
- **Ligero y nativo:** Basado en eventos de `IOKit` (sin polling intensivo), compilado como binario universal (`arm64` + `x86_64`).

### Instalación

1. Descarga y descomprime `BatteryCharge-1.1.0.zip` (o ejecuta `./build.sh`).
2. Abre **DynamicLake Pro / Playground → Settings → Plugins → Install Local**.
3. Selecciona la carpeta `BatteryCharge.dynamiclakeplugin`.

## Support / Apoyar

If you find this plugin useful, consider supporting its development:

[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-gcasanga-FFDD00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/gcasanga)

## License

MIT © [gcasanga](https://github.com/gcasanga)
