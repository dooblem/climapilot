# ClimaPilot

ClimaPilot is a local WiFi remote control for air conditioners (currently limited to some Daikin wifi modules).

![ClimaPilot Screenshot](https://github.com/dooblem/climapilot/releases/download/v0.1.0/screenshot_v0.1.0.png?raw=true)

Developed with [Flutter](https://flutter.dev/) and the [Dart](https://dart.dev/) programming language.

## Supported platforms

- Android
- Linux

Flutter can also build for iOS and Windows. Contact me if you are willing to help test one of these platforms.

## Supported air conditioners

ClimaPilot currently works with the following Daikin Wi-Fi modules:

- Daikin Wi-Fi module BRP069 with older firmware
- [Faikout module](https://codeberg.org/RevK/ESP32-Faikout)

Before installing the app, open the following address in a browser:

```text
http://YOUR-AIR-CONDITIONER-IP-ADDRESS/aircon/get_control_info
```

**Use HTTP, not HTTPS.**

If the response contains a line beginning with `ret=OK`, ClimaPilot should be able to communicate with the air conditioner.

Daikin updated their firmwares to cloud/internet only access, so check carefully before updating!

Additional models and modules may be supported in the future:

- Other devices supported by [Home Assistant](https://www.home-assistant.io/) or [pydaikin](https://github.com/fredrike/pydaikin)
- Other air-conditioner brands, which may require additional work

## Features

- **Half-degree set points**
  - Supports target temperatures in 0.5 °C increments.
  - It's a shame HA is not providing a config for half degrees. I hope it will change in the future. [HA issue here](https://github.com/home-assistant/core/issues/153989).

- **Simple and independent operation**
  - ClimaPilot does not depend on a home automation system. It will work even if HA is unavailable.

- **Fast startup**
  - The interface loads quickly, even on older phones (HA dashboard can take 1/2s to load).

- **Separate swing controls**
  - Horizontal and vertical swing buttons follow the layout of a hardware remote. Easier to adjust the flaps / air direction.

- **Room temperature corrected by offset**
  - An offset can be applied to the temperature reported by the air conditioner.
  - The Room temp displayed by HA is the aircon temperature, a few degrees higher. Having the right temperature here allows you to check how close the Airon is from the set point.

- **Additional monitor data**
  When `/aircon/get_monitordata` is available, ClimaPilot can display information such as heat-exchanger temperature and fan speed.

- **Direct local control**
  Commands are sent over the local network without relying on an external cloud service.

## Why ClimaPilot?

A few years ago, the Daikin Mobile Controler app was working fine for me.

Daikin updated the app and you cannot control your Aircon locally anymore: your are forced to update to a cloud/internet only firmware.

I kept the older firmware and first managed my air conditioners with [openHAB](https://www.openhab.org/) and later [Home Assistant](https://www.home-assistant.io/).
Home Assistant did not provide all of the controls and technical information I wanted, including a native half-degree set point and heat-exchanger temperature, so I created ClimaPilot with assistance from GitHub Copilot.

## TODO / missing

What is still missing:
* extra daikin features/controls: streamer, powerful mode...
* support for other aircons supported by [pydaikin](https://github.com/fredrike/pydaikin)
* Google Play Store : I'm waiting for the 1st users to see if I open a Google dev account (though it's cheap, I have to pay for it).
* Windows and iOS apps
- Farenheit unit

## Contributing

Bug reports, compatibility reports, feature requests, and pull requests are welcome. Please open an issue and include the air-conditioner and Wi-Fi-module models when reporting compatibility problems.

## License

ClimaPilot is licensed under the [Apache License 2.0](LICENSE).
