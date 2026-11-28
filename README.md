# BlueProx — Cross-Platform Bluetooth LE Laptop Proximity (macOS & Windows)

Detects whether two laptops (**macOS** and **Windows**) are physically **Very Close**, **Close**, **Medium**, or **Far** apart using native **Bluetooth Low Energy (BLE)** advertising + continuous RSSI scanning (`bleak` + `bless`), with zero Wi-Fi required.

## How It Solves Cross-Platform Mac ↔ Windows BLE

1. **Identity-Encoded 128-bit BLE Service UUID (`bless`):**
   - macOS CoreBluetooth randomizes MAC addresses and strips `ManufacturerData` from peripheral broadcasts, while Windows WinRT often truncates `LocalName` due to the 31-byte legacy BLE advertisement limit.
   - BlueProx encodes each laptop's OS (`macOS` / `Windows`) and short hostname directly inside a shared 128-bit BLE Service UUID (`7b4e1001-9f42-4c68-8e1a-XXXXXXXXXXXX`), so both Mac and Windows laptops **auto-discover and lock onto each other immediately**.
2. **Continuous Sub-Second RSSI Scanning (`bleak`):**
   - Runs rapid 0.85s BLE scan bursts so both macOS CoreBluetooth and Windows WinRT deliver continuous live RSSI updates instead of deduplicating after the first packet.
3. **Multipath-Resistant Kalman Filtering:**
   - BLE advertises across 3 channels (2402 / 2426 / 2480 MHz), causing sudden single-channel destructive multipath dips. BlueProx applies an upper-half trimmed window + 1D Kalman filter + 2-point path-loss calibration (`Set Close @ 0.5m` / `Set Far @ 3.0m`).
4. **Works with Any Nearby BLE Device Too:**
   - You can also click any discovered phone, watch, headset, or nearby laptop in the live list to track its proximity immediately.

## Quick Start

### On macOS
```bash
chmod +x run_mac.sh
./run_mac.sh
```
*(First run: macOS will ask to grant Bluetooth permission to Terminal / your IDE — click **Allow**.)*

### On Windows (10 / 11)
```bat
run_windows.bat
```

Then open **http://localhost:8080** on each laptop! Both laptops will automatically discover each other over Bluetooth LE and display live proximity (**Very Close / Close / Medium / Far**), smoothed RSSI (`dBm`), and estimated distance.
