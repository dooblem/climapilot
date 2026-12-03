In Daikin's local HTTP API (`/aircon/get_control_info`), the `mode` parameter is an integer representing the unit's current operating mode.

### Standard `mode` Values (BRP069A / BRP069B Wi-Fi Adapters)

| Value | Mode | Notes |
| --- | --- | --- |
| **`0`** | **Auto** | Standard value used when sending commands via `set_control_info`. |
| **`1`** | **Auto** | Returned by some models/firmware revisions instead of `0`. |
| **`2`** | **Dry (Dehumidifier)** | Target temperature (`stemp`) is typically ignored or returned as `M`. |
| **`3`** | **Cool** | Standard cooling mode. |
| **`4`** | **Heat** | Standard heating mode. |
| **`5`** | *(Unused / Reserved)* | Rarely returned on standard residential units, though memory fields like `dt5`/`dh5` still appear in the payload. |
| **`6`** | **Fan Only** | Circulates air without heating or cooling. |
| **`7`** | **Auto** | Returned by certain models (often when Auto is active on newer firmware). |

### Key Quirks & Edge Cases

* **Multiple `Auto` IDs (`0`, `1`, `7`):** Depending on the indoor unit and Wi-Fi adapter firmware, `get_control_info` may report Auto as `0`, `1`, or `7`. Parsers should map all three to `Auto`, while `0` (or `1` on some units) is the safest value to send back when setting Auto mode.
