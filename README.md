# ds3231.nim

**Native Nim** library for the **DS3231** real-time clock (Maxim/Analog Devices) on **Raspberry Pi Pico / Pico 2** (RP2040 / RP2350), built on [picostdlib](https://github.com/Martinix75/picostdlib).

Version: **0.9.0**

The DS3231 is an RTC with a **temperature-compensated crystal oscillator** (TCXO): much more accurate than the DS1307 (about ±2 ppm, a few seconds per month). Besides time and date it provides an internal temperature sensor, two alarms, a square-wave output and a 32 kHz output.

---

## Features

- Read/write time and date (24h or 12h AM/PM format, with automatic conversion between the two).
- Read the full date and time **in a single transaction** (`getDateTime`), so values are always consistent.
- Set from strings (`"14:30:00"`, `"07:30:00 PM"`, `"2026-11-30"`, `"14:30:00#2026-11-30"`).
- Automatic day-of-week calculation.
- *Century* bit (years 2000–2199).
- Internal **temperature** (0.25 °C resolution), also available as an integer-only value (no floats).
- **OSF** flag (oscillator stopped → time not reliable).
- **Alarm 1** (with seconds) and **Alarm 2** (per minute), by polling or with an interrupt on the INT/SQW pin.
- **Square-wave** output (1 Hz, 1.024 kHz, 4.096 kHz, 8.192 kHz) and **32 kHz** output.
- **Aging offset** (calibration) register.
- Oscillator enable/disable in battery mode.
- Chip presence detection on the bus (`isPresent`).

---

## Requirements

- Nim 2.x
- [picostdlib](https://github.com/Martinix75/picostdlib)
- DS3231 module (fixed I2C address **0x68**)

## Wiring

| DS3231 | Pico (example) | Notes |
|--------|----------------|-------|
| VCC    | 3V3            | the DS3231 runs from 2.3 V to 5.5 V |
| GND    | GND            | |
| SDA    | GP2 (I2C1 SDA) | any SDA pin of i2c0/i2c1 |
| SCL    | GP3 (I2C1 SCL) | any SCL pin of i2c0/i2c1 |
| SQW    | any GPIO       | optional: open drain, needs a pull-up |
| 32K    | —              | optional: open drain, needs a pull-up |

Most common modules (e.g. ZS-042) already have pull-ups on SDA/SCL.

---

## Quick start

```nim
import picostdlib
import picostdlib/pico/[stdio]
import picostdlib/hardware/[i2c]
import ds3231

stdioInitAll()
discard init(i2c1, 100_000)
2.Gpio.setFunction(I2C); 2.Gpio.pullUp()
3.Gpio.setFunction(I2C); 3.Gpio.pullUp()

var rtc = initDs3231(i2c1)
if not rtc.isPresent:
  echo "DS3231 not found!"

if rtc.getOscStopFlag():              # time not reliable (first power-up, flat battery...)
  rtc.setTimeData("12:00:00#2026-11-30")
  rtc.clearOscStopFlag()

while true:
  echo rtc.getTime(), "  ", rtc.getDate(showDay = false, extYe = true)
  echo "Temperature: ", rtc.getTemperature(), " C"
  sleepMs(1000)
```

---

## How it works (worth knowing)

- The `Ds3231` object keeps a **cache** of the registers (`rawArrayData`, index = register + 1).
- Setters take a **`dw`** (*direct write*) parameter:
  - `dw = true` (default): writes to the chip immediately, **only the registers involved** (e.g. `setTime` writes 0x00–0x02, `setDate` writes 0x03–0x06).
  - `dw = false`: only updates the cache; `setValues()` then writes time **and** date together (registers 0x00–0x06).
- The newer functions (temperature, alarms, SQW, flags...) always read and write the chip directly.

```nim
rtc.setTime(14, 30, 0, dw = false)
rtc.setDate(0, 30, 11, 26, dw = false)   # weekDay = 0 -> calculated
rtc.setValues()                          # writes everything at once
```

---

## API reference

### Initialization and status

| Function | Description |
|----------|-------------|
| `initDs3231(i2c, dsAddr = 0x68, autoEnable = false): Ds3231` | Creates the object, checks that the chip is present and reads all registers. With `autoEnable = true` it re-enables the oscillator if it was disabled. |
| `isPresent: bool` | Field: `true` if the chip answered during init. |
| `isEnable(): bool` | `true` if the oscillator is enabled (EOSC bit = 0). |
| `setEnable(enable = true, dw = true)` | Enables/disables the oscillator. **Only affects battery mode**: when powered from VCC the chip always counts. |

### Reading time and date

| Function | Returns |
|----------|---------|
| `getTime(): string` | `"hh:mm:ss"` (H24) or `"hh:mm:ss AM/PM"` (H12) |
| `getDate(showDay = true, extYe = false): string` | `"wd  dd/mm/yy"`; with `extYe = true` the year has 4 digits (century included) |
| `getDateTime(): Ds3231DateTime` | All fields in one read; hours always 0..23, full year |
| `getHours(): uint8` | Hours in the active format (0..23 or 1..12) |
| `getMinutes(): uint8` / `getSeconds(): uint8` | Minutes / seconds |
| `getPmAm(): HMode` | `AM` or `PM` (meaningful in H12) |
| `getFormat(): HFormat` | `H12` or `H24` |
| `getDay(): uint8` | Day of the week 1..7 (convention: 1 = Monday) |
| `getMonthDay(): uint8` | Day of the month 1..31 |
| `getMonth(): uint8` | Month 1..12 |
| `getYear(): uint8` | Last two digits of the year 0..99 |
| `getCentury(): bool` | `false` = 2000–2099, `true` = 2100–2199 |

```nim
type Ds3231DateTime = object
  hours, minutes, seconds: uint8    # hours always 0..23
  weekDay, monthDay, month: uint8
  year: uint16                      # e.g. 2026
```

### Setting time and date

| Function | Description |
|----------|-------------|
| `setTime(hours, minutes, seconds, format = H24, amPm = AM, dw = true)` | Sets the time. In H12, `hours` is 1..12 plus `amPm`. |
| `setTimeStr(time, dw = true)` | `"hh:mm:ss"` / `"hh:mm"` → H24; `"hh:mm:ss AM"` / `"... PM"` → H12. |
| `setDate(weekDay = 1, monthDay = 1, month = 1, year = 75, dw = true)` | 2-digit `year`. `weekDay = 0` → calculated from the date. The century bit is preserved. |
| `setDateStr(date, weekDay = 0, dw = true)` | `"yyyy-mm-dd"` (also sets the century) or `"yy-mm-dd"`. |
| `setTimeData(str, dw = true)` | `"hh:mm:ss#yyyy-mm-dd"` or `"hh:mm:ss#yyyy-mm-dd#wd"`; leading/trailing `#` are accepted. |
| `setFormat(format = H24, dw = true)` | Switches between H12 and H24 **converting the hour** (15:00 ↔ 3:00 PM). |
| `setAmPm(amPm = AM, dw = true)` | Changes AM/PM (ignored in H24). |
| `setCentury(cent = false, dw = true)` | Sets the century bit. |
| `setValues()` | Writes the cached time and date to the chip (after setters called with `dw = false`). |
| `calcWeekDay(year: uint16, month, day: uint8): uint8` | Day of the week of a date (1 = Monday .. 7 = Sunday). |

### Temperature

| Function | Description |
|----------|-------------|
| `getTemperature(): float32` | Temperature in °C (0.25 °C resolution). |
| `getTemperatureX100(): int16` | Temperature in hundredths of a degree (e.g. `2525` = 25.25 °C), no floats: handy on the RP2040 (no FPU). |
| `forceTempConversion(maxPolls = 2000): bool` | Forces a new measurement and waits for it to finish (max ~200 ms). `false` = timeout. |

The chip measures on its own every 64 s. This is the temperature **of the chip** (rated accuracy ±3 °C): fine as an indication of ambient temperature, not as a precision thermometer.

```nim
let t = rtc.getTemperatureX100()
let sign = if t < 0: "-" else: ""
echo sign, abs(t) div 100, ".", abs(t) mod 100, " C"
```

### Oscillator Stop Flag (OSF)

| Function | Description |
|----------|-------------|
| `getOscStopFlag(): bool` | `true` if the oscillator has stopped at least once: the time should be treated as invalid. |
| `clearOscStopFlag()` | Clears the flag (do it after setting the time again). |

### Alarms

| Function | Description |
|----------|-------------|
| `setAlarm1(mode, seconds = 0, minutes = 0, hours = 0, dayDate = 1, enableInt = true)` | Programs Alarm 1. |
| `setAlarm2(mode, minutes = 0, hours = 0, dayDate = 1, enableInt = true)` | Programs Alarm 2 (always fires at second 00). |
| `checkAlarm(alarm): bool` | `true` if the alarm has fired (works with the interrupt disabled too). |
| `clearAlarm(alarm)` | Clears the flag (and releases the INT pin). |
| `setAlarmInterrupt(alarm, enable = true)` | Enables/disables the interrupt on the INT/SQW pin (enabling also sets INTCN = 1). |

`alarm` is `Alarm1` or `Alarm2`. `hours` is always given as **0..23**: the library converts it to the format the clock is running in.

| `Alarm1Mode` | Fires... |
|--------------|----------|
| `A1EverySecond` | every second |
| `A1MatchSec` | when seconds match (once a minute) |
| `A1MatchMinSec` | minutes and seconds (once an hour) |
| `A1MatchHourMinSec` | hours, minutes, seconds (once a day) |
| `A1MatchDateHourMinSec` | day of month + time (once a month) |
| `A1MatchDayHourMinSec` | day of week + time (once a week) |

| `Alarm2Mode` | Fires... |
|--------------|----------|
| `A2EveryMinute` | every minute (at second 00) |
| `A2MatchMin` | when minutes match (once an hour) |
| `A2MatchHourMin` | hours and minutes (once a day) |
| `A2MatchDateHourMin` | day of month + hours:minutes |
| `A2MatchDayHourMin` | day of week + hours:minutes |

```nim
# Alarm 1: every day at 07:30:00, with interrupt on the INT pin
rtc.setAlarm1(A1MatchHourMinSec, seconds = 0, minutes = 30, hours = 7)

# Alarm 2: every Monday at 18:00, polling only
rtc.setAlarm2(A2MatchDayHourMin, minutes = 0, hours = 18, dayDate = 1, enableInt = false)

while true:
  if rtc.checkAlarm(Alarm1):
    echo "Wake up!"
    rtc.clearAlarm(Alarm1)
  sleepMs(200)
```

The INT/SQW pin is **open drain, active low**: with the interrupt enabled it goes low when the alarm fires and stays low until `clearAlarm` is called. On the Pico side it needs a pull-up (internal or external) and a falling-edge interrupt.

### Square wave and 32 kHz output

| Function | Description |
|----------|-------------|
| `setSquareWave(freq = Sqw1Hz, batteryBacked = false)` | Square wave on the INT/SQW pin (INTCN = 0: alarms no longer drive the pin). `batteryBacked = true` keeps it running on battery. |
| `disableSquareWave()` | Back to interrupt mode (INTCN = 1). |
| `set32kHz(enable = true)` | Enables/disables the 32.768 kHz output on the 32K pin. |

`SqwFreq`: `Sqw1Hz`, `Sqw1024Hz`, `Sqw4096Hz`, `Sqw8192Hz`.

```nim
rtc.setSquareWave(Sqw1Hz)   # one pulse per second: useful as a "tick" or for an LED
```

### Calibration (aging offset)

| Function | Description |
|----------|-------------|
| `getAgingOffset(): int8` | Reads the calibration value. |
| `setAgingOffset(offset: int8, applyNow = true)` | Writes the value (about 0.1 ppm per step at 25 °C: positive slows down, negative speeds up). With `applyNow` it forces a conversion so the value takes effect immediately. |

---

## Full example

The file contains a demo under `when isMainModule` (I2C1 on GP2/GP3): chip presence, OSF check, continuous reading of time/date with every method, temperature and raw registers. Compile the file as the main program to try it.

If nothing shows up on the serial console, first check that your user is in the `dialout` group (`uucp` on Arch) and that the build has `pico_enable_stdio_usb(... 1)`.

---

## Changelog

### 0.9.0
- **Fixed**: `setEnable` (wrong register, 0x0E was never written); `getCentury`/`setCentury` (year register used instead of 0x05); month corrupted by the century bit; read past the end of the array in `initDs3231`; `writeRegisters` now works for any register; setters no longer write stale time/date back from the cache; `dw = false` is honoured; `setFormat` converts the hour; `setAmPm` ignored in H24; `isEnable` re-reads the chip; presence test ends with a STOP on the bus.
- **Improved**: `setTimeStr` (AM/PM, optional seconds), `setDateStr` (4- or 2-digit year, century, automatic day of week), `setTimeData` (`#` tolerated, single write), fewer I2C transactions in `getHours`, `getTime`, `setTime`.
- **New**: `getDateTime`, `calcWeekDay`, temperature, OSF flag, Alarms 1 and 2, square wave, 32 kHz, aging offset.
- **Behaviour changes**: `setDateStr` and `setTimeData` now default to `dw = true`; `isEnable` requires `var Ds3231`.

### 0.8.2 and earlier
- Version derived from the DS1307 library.
