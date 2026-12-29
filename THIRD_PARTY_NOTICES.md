# Third-party notices

Wattly includes code and data from the projects below. Each is used under the
license reproduced or linked here.

## smctl

- Source: https://github.com/leaperone/smctl
- Used in (ported and adapted to Swift): `Sources/SMCKit/FourCharCode.swift`,
  `Sources/SMCKit/SMCBackend.swift`, `Sources/SMCKit/SMCDataDecoder.swift`,
  `Sources/BatteryKit/FanController.swift`, `Sources/BatteryKit/FanCapabilityDetector.swift`,
  `Sources/BatteryKit/PowerTelemetry.swift`, `Sources/WattlyKit/FanPolicy.swift`,
  `Sources/WattlyKit/AlertEngine.swift`, and the matching tests in `Tests/`
- License: MIT, reproduced verbatim from the project's `LICENSE` file:

```
MIT License

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## WhatCable

- Source: https://github.com/darrylmorley/whatcable
- Used in: `Tests/USBKitTests/Fixtures/cable-vdo-oracle.json` (cable e-marker VDO
  test vectors from the WhatCable community cable database). The Connections tab
  is an independent implementation inspired by WhatCable's feature set.
- License: MIT

```
MIT License

Copyright (c) 2026 Darryl Morley

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.

```

## The USB ID Repository (usb.ids)

- Source: http://www.linux-usb.org/usb.ids
- Used in: `Sources/USBKit/Resources/usb.ids` (a small subset of vendor IDs)
- License: dual-licensed under the GNU General Public License, version 2 or later,
  or the 3-clause BSD license. Wattly uses it under the BSD-3-Clause terms.
