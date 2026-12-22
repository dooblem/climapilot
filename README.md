# ClimaPilot

A local/wifi remote control for some Air Conditioners (currently only some Daikin models).

![ClimaPilot Screenshot](https://github.com/dooblem/climapilot/releases/download/v0.1.0/screenshot_v0.1.0.png?raw=true)

Developed with [Flutter](https://flutter.dev/), in [Dart](https://dart.dev/) language.

Supported platforms: Android, Linux
* Flutter can also build for iOS or Windows. Feel free to contact me if your are willing to test.

## Supported Aircons

Currently, only the following Wifi modules are working (Daikin only):
* Daikin Wifi module BRP069 (old firmwares only)
* Faikout module

Before installing the app, you can check with your browser: `http://YOUR-AIRCON-IP-ADDRESS/aircon/get_control_info`

(plain http, no https! )

If you see a line starting with `ret=OK`, your aircon will work with ClimaPilot.

Daikin updated their firmwares to cloud/internet only access, so check carefully before updating!

What additional Aircons may be supported in the future:
* other Aircons/modules supported by HA or [pydaikin](https://github.com/fredrike/pydaikin)
* other Aircon brands, though it will require some work

## Features

I tried to make it better than than [Home Assistant](https://www.home-assistant.io/) or other home automation systems:

* __Half Degrees__ set point
  * It's a shame HA is not providing a config for half degrees. I hope it will change in the future. [HA issue here](https://github.com/home-assistant/core/issues/153989).
* More __simple/robust__
  * Not dependent of an home automation system. Will work even if HA is down.
* __Quicker__ to load
  * HA dashboard takes 1 or 2s to load on my old phone
* __Handy Swing__ Horizontal / Vertical controls
  * 2 buttons for horiz/vertical swings, like the hardware remote: more handy to fine tune the flaps than the single selector.
* __Room temperature__ corrected by offset
  * Room temp displayed by HA is the aircon temperature, a few degrees higher. Having the right temperature here allows you to check how close the Airon is from the set point.
* Additional __monitor data__
  * if your Aircon supports the `/aircon/get_monitordata` endpoint: Heat Exchanger temperature, Fan speed

## Why I developped this

A few years ago, the Daikin Mobile Controler app was working fine for me.

Daikin updated the app and you cannot control your Aircon locally anymore: your are forced to update to a cloud/internet only firmware.

I decided to keep the old firmware, and managed my Aircons with [openHAB](https://www.openhab.org/), then [Home Assistant](https://www.home-assistant.io/).

The fact that HA is not handling half degree set point, and is missing some technical info like the heat exchanger temp bothered me, so I decided to create this app (with great help of Github Copilot).

## TODO / missing

What is still missing:
* extra daikin features/controls: streamer, powerful mode...
* support for other aircons supported by [pydaikin](https://github.com/fredrike/pydaikin)
* Google Play Store : I'm waiting for the 1st users to see if I open a Google dev account (though it's cheap, I have to pay for it).
* Windows and iOS apps

Feel free to open issues / contact me!
