#[
  ds3231.nim - Native Nim driver for the DS3231 RTC (I2C)
  ========================================================

  Description:
    Driver for the Maxim/Analog Devices DS3231 extremely accurate
    I2C real-time clock with integrated temperature-compensated
    crystal oscillator (TCXO).
    Supports time/date (12h/24h, century), single-transaction reads,
    internal temperature sensor, Alarm 1 and Alarm 2 (polling or
    interrupt), square-wave and 32 kHz outputs, aging offset and
    oscillator stop flag (OSF).

  Target:     Raspberry Pi Pico / Pico 2 (RP2040 / RP2350)
  Depends:    picostdlib  (https://github.com/Martinix75/picostdlib)
  Bus:        I2C, fixed address 0x68
  Datasheet:  https://www.analog.com/media/en/technical-documentation/data-sheets/DS3231.pdf

  Version:    0.9.0
  Tested:     Nim 2.2.x, picostdlib (experimental branch), RP2040
  Author:     Martin Andrea (Martinix75)

  SPDX-License-Identifier: MIT

  The MIT License (MIT)
  Copyright (c) 2025-2026 Martin Andrea (Martinix75)

  Permission is hereby granted, free of charge, to any person obtaining
  a copy of this software and associated documentation files (the
  "Software"), to deal in the Software without restriction, including
  without limitation the rights to use, copy, modify, merge, publish,
  distribute, sublicense, and/or sell copies of the Software, and to
  permit persons to whom the Software is furnished to do so, subject to
  the following conditions:

  The above copyright notice and this permission notice shall be
  included in all copies or substantial portions of the Software.

  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
  EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
  MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
  IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
  CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
  TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
  SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
]#

import picostdlib/hardware/[i2c]
from std/strformat import fmt
from std/strutils import parseInt, split, strip, splitWhitespace, toUpperAscii # [~]

let ds3231Ver = "1.0.0" #derivata da ds1307; ver0.9.0 debug completo + temperatura, allarmi, SQW, OSF, aging. # [~]

type
  Ds3231* = object #creazione oggetto (nello stack).
    ds3231addr: I2cAddress #adess device 0x68.
    i2c: ptr I2cInst #blok device (i2c0 or i2c1)..
    rawArrayData: array[20, byte] #byte grezzi: indice = registro+1 (reg 0x00 -> [1] ... reg 0x12 -> [19]). # [~]
    isPresent*: bool

  HFormat* = enum #enumerazione per formato ora 24h o 12h ver0.4.0
    H12, H24
  HMode* = enum #enumerazione Mattino(AM) pomeriggio(PM) ver0.4.0.
    AM, PM
  Ds3231DateTime* = object #data e ora lette TUTTE in una sola lettura (niente scavalcamenti tra un registro e l'altro). # [+]
    hours*: uint8    #sempre in formato 24h (0..23), anche se il chip lavora in 12h. # [+]
    minutes*: uint8 # [+]
    seconds*: uint8 # [+]
    weekDay*: uint8  #1..7 (convenzione libreria: 1 = lunedi). # [+]
    monthDay*: uint8 #1..31 # [+]
    month*: uint8    #1..12 # [+]
    year*: uint16    #anno completo (2000..2199, tiene conto del bit century). # [+]
  SqwFreq* = enum #frequenze dell'uscita onda quadra (bit RS2:RS1 del registro 0x0E). # [+]
    Sqw1Hz = 0, Sqw1024Hz = 1, Sqw4096Hz = 2, Sqw8192Hz = 3 # [+]
  DsAlarm* = enum #quale dei due allarmi. # [+]
    Alarm1, Alarm2 # [+]
  Alarm1Mode* = enum #modi allarme 1 (ha anche i secondi). # [+]
    A1EverySecond,         #scatta ogni secondo. # [+]
    A1MatchSec,            #quando i secondi coincidono (1 volta al minuto). # [+]
    A1MatchMinSec,         #minuti e secondi (1 volta all'ora). # [+]
    A1MatchHourMinSec,     #ore, minuti e secondi (1 volta al giorno). # [+]
    A1MatchDateHourMinSec, #giorno del mese + ore:min:sec (1 volta al mese). # [+]
    A1MatchDayHourMinSec   #giorno della settimana + ore:min:sec (1 volta a settimana). # [+]
  Alarm2Mode* = enum #modi allarme 2 (niente secondi: scatta sempre al secondo 00). # [+]
    A2EveryMinute,         #scatta ogni minuto (al secondo 00). # [+]
    A2MatchMin,            #quando i minuti coincidono (1 volta all'ora). # [+]
    A2MatchHourMin,        #ore e minuti (1 volta al giorno). # [+]
    A2MatchDateHourMin,    #giorno del mese + ore:min. # [+]
    A2MatchDayHourMin      #giorno della settimana + ore:min. # [+]
  # <<< MOD 4

# ----- Prototype Procedures ---------
proc initDs3231*(i2c: ptr I2cInst; dsAddr: uint8=0x68; autoEnable: bool=false): Ds3231 #inizializza il dispositivo
proc isEnable*(self: var Ds3231): bool #controlla se l'oscillatore è abilitato (vale solo per modalità batteria). # [~]
proc getFormat*(self: var Ds3231): HFormat #ottiene con ceh formato è settato H12, o H24).
proc getTime*(self: var Ds3231): string #ottine la stringa tempo {ora}:{minuti}:{secondi}:{AM o PM}.
proc getDate*(self: var Ds3231; showDay: bool=true; extYe: bool=false): string #ottiele la string data {giorno} {num giorno}/{mese}/{anno}.
proc getSeconds*(self: var Ds3231): uint8  #ottiene solo i SECONDI uint8.
proc getMinutes*(self: var Ds3231): uint8 #ottiene solo i MINUTI uint8.
proc getHours*(self:var Ds3231): uint8 #ottiene solo le ORE uint8.
proc getPmAm*(self: var Ds3231): HMode #ottiene se è Pm o Am (HMode).
proc getDay*(self: var Ds3231): uint8 #ottine il giorno niumero giorno 1= lunedi, 2 =martedi...
proc getMonthDay*(self: var Ds3231): uint8 #ottine la cifra da calndario del giono (1..31) uin8
proc getMonth*(self: var Ds3231): uint8 #ottiene il numero del mese (1..12) uint8
proc getYear*(self: var Ds3231): uint8 #ottiene le ultime due cifre dell'anno (00..99) uint8
proc getCentury*(self: var Ds3231): bool #ottive se il bit CENTURI (se 0 = 2000..2099; se 1 = 2100, 2199).
proc setTime*(self: var Ds3231; hours:uint8=0; minutes:uint8=0; seconds: uint8=0; format: HFormat=H24; amPm:HMode=AM; dw: bool = true) #imposta il tempo fornendo le singole cifre (uint8).
proc setTimeStr*(self: var Ds3231; time: string; dw: bool = true) #imposta il tempo fornendo una stringa (es: "12:45:01")
proc setDate*(self: var Ds3231; weekDay:uint8=1; monthDay:uint8=1; month:uint8=1; year: uint8=75; dw: bool = true) #setta la data fornenso i singoli numeri (uint8)
proc setDateStr*(self: var Ds3231; date: string; weekDay: uint8 = 0; dw: bool = true) #setta la data da stringa (es: "2025-11-03"); weekDay=0 -> calcolato. # [~]
proc setTimeData*(self: var Ds3231; str: string; dw: bool = true) # [~]
proc setAmPm*(self: var Ds3231; amPm:HMode=AM; dw: bool = true)
proc setFormat*(self: var Ds3231; format: HFormat=H24; dw: bool = true)
proc setEnable*(self: var Ds3231; enable: bool=true; dw: bool = true) #abilita il conter (ma valse solo se va in mod batteria!!!)
proc setValues*(self: var Ds3231)
proc setCentury*(self: var Ds3231; cent: bool = false; dw: bool = true) #setta il bit century.. 0 = 2000-> 2099, se 1 = 2100->2199.
proc getDateTime*(self: var Ds3231): Ds3231DateTime #legge data e ora in un colpo solo. # [+]
proc calcWeekDay*(year: uint16; month, day: uint8): uint8 #calcola il giorno della settimana (1 = lunedi .. 7 = domenica). # [+]
proc getTemperatureX100*(self: var Ds3231): int16 #temperatura in centesimi di grado (2525 = 25.25 C), senza float. # [+]
proc getTemperature*(self: var Ds3231): float32 #temperatura in gradi C (risoluzione 0.25 C). # [+]
proc forceTempConversion*(self: var Ds3231; maxPolls: int = 2000): bool #forza una nuova misura di temperatura (bit CONV). # [+]
proc getOscStopFlag*(self: var Ds3231): bool #true = l'oscillatore si è fermato (ora non affidabile). # [+]
proc clearOscStopFlag*(self: var Ds3231) #azzera il flag OSF (da fare dopo aver rimesso l'ora). # [+]
proc set32kHz*(self: var Ds3231; enable: bool = true) #abilita/disabilita l'uscita 32kHz. # [+]
proc setSquareWave*(self: var Ds3231; freq: SqwFreq = Sqw1Hz; batteryBacked: bool = false) #onda quadra sul pin INT/SQW. # [+]
proc disableSquareWave*(self: var Ds3231) #pin INT/SQW in modalità interrupt (INTCN=1). # [+]
proc getAgingOffset*(self: var Ds3231): int8 #legge il registro di taratura (aging offset). # [+]
proc setAgingOffset*(self: var Ds3231; offset: int8; applyNow: bool = true) #scrive il registro di taratura. # [+]
proc setAlarm1*(self: var Ds3231; mode: Alarm1Mode; seconds: uint8 = 0; minutes: uint8 = 0; hours: uint8 = 0; dayDate: uint8 = 1; enableInt: bool = true) #programma l'allarme 1. # [+]
proc setAlarm2*(self: var Ds3231; mode: Alarm2Mode; minutes: uint8 = 0; hours: uint8 = 0; dayDate: uint8 = 1; enableInt: bool = true) #programma l'allarme 2. # [+]
proc checkAlarm*(self: var Ds3231; alarm: DsAlarm): bool #true se l'allarme è scattato (flag A1F/A2F). # [+]
proc clearAlarm*(self: var Ds3231; alarm: DsAlarm) #azzera il flag dell'allarme (rilascia il pin INT). # [+]
proc setAlarmInterrupt*(self: var Ds3231; alarm: DsAlarm; enable: bool = true) #abilita/disabilita l'interrupt dell'allarme sul pin INT. # [+]
proc readRegisters(self: var Ds3231; register:uint8; numRegRead: uint8): bool {.inline, discardable.} # [~]
proc writeRegisters(self: Ds3231; register: uint8; numRegWrite: uint8)  {.inline.}
proc bcdToUint8(self: Ds3231; data: uint8): uint8 {.inline.}
proc uint8ToBCD(self: Ds3231; data: uint8): uint8
proc writeData(self: var Ds3231)
proc readReg(self: var Ds3231; register: uint8): uint8 # [+]
proc writeReg(self: var Ds3231; register: uint8; value: uint8) # [+]
proc encodeHours(self: Ds3231; hours: uint8; format: HFormat; amPm: HMode): uint8 # [+]
proc hoursTo24(self: Ds3231; raw: uint8): uint8 # [+]
proc hoursFrom24(self: Ds3231; h24: uint8; format: HFormat): uint8 # [+]
# ----- END Prototype Procedures -----

# ----- Public Procedures ------------
proc initDs3231*(i2c: ptr I2cInst; dsAddr: uint8=0x68; autoEnable: bool=false): Ds3231 =
  result = Ds3231(i2c: i2c, ds3231addr: dsAddr.I2cAddress)
  let regTest: uint8 = 0x00 #prova a scrivere il puntatore registro per test # [~]
  let testComponent = writeBlocking(result.i2c, result.ds3231addr, regTest.addr, 1, false) #se non c'è torna un negativo.. # [~]
  result.isPresent = testComponent >= 0 # [~]
  if result.isPresent: # [+]
    result.readRegisters(0x00, 19) #legge tutti i 19 registri (0x00..0x12). # [~]
    if (result.rawArrayData[15] and 0x80) == 0x80 and autoEnable == true: # [~]
      result.setEnable(true) # [~]

proc isEnable*(self: var Ds3231): bool = #ritorna true = enable (conta) false = disable (non conta). # [~] (era self: Ds3231)
  self.readRegisters(0x0E, 1) # [+]
  if self.rawArrayData[15] shr 7 == 0: # se 0 = abilitato
    result = true
  elif self.rawArrayData[15] shr 7 == 1: #se 1 = disabilitato (reg 0x0E = indice 15) # [~]
    result = false

# ----- Get Values in Register ---------
proc getFormat*(self: var Ds3231): HFormat =
  self.readRegisters(0x02, 1)
  if (self.rawArrayData[3] and 0x40) == 64: #bisogna leggere sul [2] il valore?
    result = H12
  elif (self.rawArrayData[3] and 0x40) == 0: #0 = H24  bit6 basso.
    result = H24 #ora ritorna H24 (prima anche lei H12) ver0.5.0.

proc getTime*(self: var Ds3231): string = #gettime() riscritta ver0.4.2 da la stringa del tempo
  self.readRegisters(0x00, 3)
  let
    seconds: uint8 = self.bcdToUint8(self.rawArrayData[1] and 0x7F) #maschera il 7bit (dei secondi).
    minutes: uint8 = self.bcdToUint8(self.rawArrayData[2]) #i minuti son apposto no maschere.
  var hours: uint8
  if (self.rawArrayData[3] and 0x40) == 0: # siamo in modalita H24!
    hours = self.bcdToUint8(self.rawArrayData[3] and 0x3F)
    result = fmt "{hours:02}:{minutes:02}:{seconds:02}"
  elif (self.rawArrayData[3] and 0x40) == 64: # siamo in modalita H12!
    hours = self.bcdToUint8(self.rawArrayData[3] and 0x1F)
    let amPm = if (self.rawArrayData[3] and 0x20) == 0x20: PM else: AM # [+]
    result = fmt "{hours:02}:{minutes:02}:{seconds:02} {amPm}" # [~]

proc getDate*(self: var Ds3231; showDay: bool=true; extYe: bool=false): string = #ver0.6.2 aggiunto se vedere il giorno o no.data20025/25ver070.
  #echo("Prendo il SOLO la data...")
  self.readRegisters(0x03, 4) #legge dal4 registro (0x03) e tuti i seguenti 3.
  let
    day = self.bcdToUint8(self.rawArrayData[4])
    date = self.bcdToUint8(self.rawArrayData[5])
    month = self.bcdToUint8(self.rawArrayData[6] and 0x1F) #maschera il bit century. # [~]
    century: uint = if (self.rawArrayData[6] and 0x80) == 0x80: 100 else: 0 # [+]
    year = if extYe == false: uint(self.bcdToUint8(self.rawArrayData[7])) else: 2000'u + century + uint(self.bcdToUint8(self.rawArrayData[7])) # [~]
  if showDay == true:
    result = fmt "{day:02}  {date:02}/{month:02}/{year:02}"
  else:
    result = fmt "{date:02}/{month:02}/{year:02}"

proc getSeconds*(self: var Ds3231): uint8 = #ritorna i secondi (numerico) ver0.2.0.
  self.readRegisters(0x00, 1) #legge il primo registro 0x00 e solo quello (1).
  result = self.rawArrayData[1] and 0x7F #maschero il bit di run.
  result = self.bcdToUint8(result) #torna i secondi in binario (convertiti).

proc getMinutes*(self: var Ds3231): uint8 = #ritorna i minuti (numero) ver0.2.0.
  self.readRegisters(0x01 ,1) #segge il secondo registro (0x01) e solo quello.
  result = self.bcdToUint8(self.rawArrayData[2])

proc getHours*(self: var Ds3231): uint8 = #ritorna le ore (numero) ver0.2.0.
  #self.readData()
  self.readRegisters(0x02, 1)
  if (self.rawArrayData[3] and 0x40) == 0: #bit6 basso = H24. # [~]
    result = self.rawArrayData[3] and 0x3F #maschero bit am/pm.
  else: #bit6 alto = H12. # [~]
    result = self.rawArrayData[3] and 0x1F #maschero bit am/pm maschera anchebit5 Ver0.4.0.
  result = self.bcdToUint8(result)

proc getPmAm*(self: var Ds3231): HMode = #ritorna se AM = 0 Pm = 1 (da valutare se tenere cosi)ver0.2.0.
  self.readRegisters(0x02, 1)
  if ((self.rawArrayData[3] and 0x20) shr 5) == 0:
    result = AM #ver0.5.0. reinvertio AM <-->Pm errore in set.
  elif ((self.rawArrayData[3] and 0x20) shr 5) == 1:
    result = PM #ver0.5.0. reinvertio AM <-->Pm errore in set.

proc getDay*(self: var Ds3231): uint8 = #ritorna il giorno della settimana (1..7) ver0.2.0.
  self.readRegisters(0x03, 1)
  # [~] result = self.rawArrayData[4]
  result = self.rawArrayData[4] and 0x07 # [~]
  result = self.bcdToUint8(result)

proc getMonthDay*(self: var Ds3231): uint8 = #ritorna il giorno del mese (1..31) ver0.2.0.
  self.readRegisters(0x04, 1)
  # [~] result = self.rawArrayData[5]
  result = self.rawArrayData[5] and 0x3F # [~]
  result = self.bcdToUint8(result)

proc getMonth*(self: var Ds3231): uint8 = #ritorna il numero del mese (1..12) ver0.2.0.
  self.readRegisters(0x05, 1)
  # [~] result = self.rawArrayData[6]
  result = self.rawArrayData[6] and 0x1F #maschera il bit7 (century). # [~]
  result = self.bcdToUint8(result)
# <<< MOD 16

proc getYear*(self: var Ds3231): uint8 = #ritorna le ultime 2 cifre dell'anno (00.99) ver 0.2.0.
  self.readRegisters(0x06, 1)
  result = self.rawArrayData[7]
  result = self.bcdToUint8(result)

proc getCentury*(self: var Ds3231): bool =
  self.readRegisters(0x05, 1)
  if (self.rawArrayData[6] and 0x80) == 0x80: #controlla il bit7 del reg 05h: se 1 = 2100...2199.. # [~]
    result = true
  else: #altriment.. se 0 = 2000..2099
    result = false

# ----- END Get Values in Register ---------
# ----- Set Values in Register ---------
proc setTime*(self: var Ds3231; hours:uint8=0; minutes:uint8=0; seconds: uint8=0; format: HFormat=H24; amPm:HMode=AM; dw: bool = true) = #setta l'orario riscritta ver0.5.0.
  #self.setFormat(format)
  self.rawArrayData[1] = self.uint8ToBCD(seconds) and 0x7F #secondi
  self.rawArrayData[2] = self.uint8ToBCD(minutes) #minuti
  self.rawArrayData[3] = self.encodeHours(hours, format, amPm) #ore + bit6 (12/24) + bit5 (AM/PM). # [~]
  if dw == true: # [~]
    self.writeRegisters(0x00, 3) #scrive solo secondi, minuti, ore. # [~]

proc setTimeStr*(self: var Ds3231; time: string; dw: bool = true) = #prende una stringa in formato time (hh:mm::ss).
  var # [~]
    amPm = AM # [~]
    format = H24 # [+]
  let # [~]
    parts = time.strip().splitWhitespace() # [+]
    timeSplit = parts[0].split(":") # [~]
    hours = uint8(parseInt(timeSplit[0])) # [~]
    minutes = uint8(parseInt(timeSplit[1])) # [~]
    seconds = if timeSplit.len > 2: uint8(parseInt(timeSplit[2])) else: 0'u8 # [~]
  if parts.len > 1: # [+]
    case parts[^1].toUpperAscii() # [+]
    of "AM": format = H12 # [+]
    of "PM": # [+]
      format = H12 # [+]
      amPm = PM # [+]
    else: discard # [+]
  self.setTime(hours, minutes, seconds, format, amPm, dw) # [~]
  # <<< MOD 19

proc setDate*(self: var Ds3231; weekDay:uint8=1; monthDay:uint8=1; month:uint8=1; year: uint8=75; dw: bool = true) = #imposta data.
  var wd = weekDay # [+]
  if wd == 0: # [+]
    let fullYear = 2000'u16 + (if (self.rawArrayData[6] and 0x80) == 0x80: 100'u16 else: 0'u16) + year.uint16 # [+]
    wd = calcWeekDay(fullYear, month, monthDay) # [+]
  self.rawArrayData[4] = self.uint8ToBCD(wd) #giorno settimana # [~]
  self.rawArrayData[5] = self.uint8ToBCD(monthDay) #giorno del mese
  self.rawArrayData[6] = (self.rawArrayData[6] and 0x80) or self.uint8ToBCD(month) #mese (conserva il century) # [~]
  self.rawArrayData[7] = self.uint8ToBCD(year) #anno
  if dw == true:
    self.writeRegisters(0x03, 4) #scrive solo giorno sett., giorno, mese, anno. # [~]

proc setDateStr*(self: var Ds3231; date: string; weekDay: uint8 = 0; dw: bool = true) = #prende una stringa in formato data (yyyy-mm-dd). # [~] (era weekDay: uint8; dw: bool=false)
  let # [~]
    dateSplit = date.strip().split("-") # [~]
    fullYear = parseInt(dateSplit[0]) # [+]
    year = uint8(fullYear mod 100) # [~]
    month = uint8(parseInt(dateSplit[1])) # [~]
    monthDay = uint8(parseInt(dateSplit[2])) # [~]
  if fullYear >= 100: #anno a 4 cifre: imposta il century nella cache. # [+]
    if fullYear >= 2100: self.rawArrayData[6] = self.rawArrayData[6] or 0x80 # [+]
    else: self.rawArrayData[6] = self.rawArrayData[6] and 0x7F # [+]
  self.setDate(weekDay, monthDay, month, year, dw)

proc setTimeData*(self: var Ds3231; str: string; dw: bool = true) = #setta tempo e data assieme (hh:mm:ss#yyyy-MM-dd#dayweek) # [~] (era dw: bool=false)
  let splitFields = str.strip(chars = {'#', ' '}).split("#") # [~]
  #echo splitFields
  self.setTimeStr(splitFields[0], false) # [~]
  let wd = if splitFields.len > 2 and splitFields[2].len > 0: uint8(parseInt(splitFields[2])) else: 0'u8 # [+]
  self.setDateStr(splitFields[1], wd, false) # [~]
  #self.setDate(splitFields[2], splitFields[3])
  if dw == true:
    self.writeData()

proc setAmPm*(self: var Ds3231; amPm:HMode=AM; dw: bool = true) =
  if dw == true: self.readRegisters(0x02, 1) # [+]
  if (self.rawArrayData[3] and 0x40) == 0: return #in H24 non c'è AM/PM. # [+]
  if amPm == PM: #ver060. invertiti AM <-->PM.
    #echo("set PMAM : PM")
    self.rawArrayData[3] = self.rawArrayData[3] or 0x20 #PM = bit5 a 1. # [~]
  elif amPm == AM: #ver060. invertiti AM <-->PM.
    #echo("set PMAM : AM")
    self.rawArrayData[3] = self.rawArrayData[3] and 0x5F #AM = bit5 a 0. # [~]
  if dw == true:
    self.writeRegisters(0x02, 1) # [~]

proc setFormat*(self: var Ds3231; format: HFormat=H24; dw: bool = true) = #seleziona il formato 12/24 ver040.
  if dw == true: self.readRegisters(0x02, 1) # [~]
  let h24 = self.hoursTo24(self.rawArrayData[3]) #ora attuale in 24h. # [~]
  self.rawArrayData[3] = self.hoursFrom24(h24, format) #riscritta nel nuovo formato. # [~]
  if dw == true: # [~]
    self.writeRegisters(0x02, 1) # [~]

proc setEnable*(self: var Ds3231; enable: bool=true; dw: bool = true) =  #cambio nome Ver0.3.1
  if dw == true: self.readRegisters(0x0E, 1) #rilegge il registro di controllo. # [+]
  if enable == true:
    self.rawArrayData[15] = self.rawArrayData[15] and 0x7F #EOSC = 0 -> oscillatore abilitato. # [~]
  elif enable == false:
    self.rawArrayData[15] = self.rawArrayData[15] or 0x80 #EOSC = 1 -> fermo (solo a batteria). # [~]
  if dw == true:
    self.writeRegisters(0x0E, 1) # [~]
    #self.writeRegisters(0x00, 1)

proc setValues*(self: var Ds3231) = #alias per la scrittura ma pubblica.
  self.writeData()

proc setCentury*(self: var Ds3231; cent: bool = false; dw: bool = true) =
  self.readRegisters(0x05, 1)
  if cent == false: # se falso...
      self.rawArrayData[6] = self.rawArrayData[6] and 0x7F #tieni a zero il bit century. # [~]
  else: #se vero....
      self.rawArrayData[6] = self.rawArrayData[6] or 0x80 #ponilo a 1. # [~]
  if dw == true:
    self.writeRegisters(0x05, 1) # [~]

proc getDateTime*(self: var Ds3231): Ds3231DateTime = #una sola lettura di 7 registri = valori coerenti tra loro. # [+]
  self.readRegisters(0x00, 7) # [+]
  result.seconds = self.bcdToUint8(self.rawArrayData[1] and 0x7F) # [+]
  result.minutes = self.bcdToUint8(self.rawArrayData[2] and 0x7F) # [+]
  result.hours = self.hoursTo24(self.rawArrayData[3]) #sempre 0..23. # [+]
  result.weekDay = self.rawArrayData[4] and 0x07 # [+]
  result.monthDay = self.bcdToUint8(self.rawArrayData[5] and 0x3F) # [+]
  result.month = self.bcdToUint8(self.rawArrayData[6] and 0x1F) # [+]
  result.year = 2000'u16 + (if (self.rawArrayData[6] and 0x80) == 0x80: 100'u16 else: 0'u16) + self.bcdToUint8(self.rawArrayData[7]).uint16 # [+]

proc calcWeekDay*(year: uint16; month, day: uint8): uint8 = #algoritmo di Sakamoto (valido dal 1753 in poi). # [+]
  const t = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4] # [+]
  var y = year.int # [+]
  if month < 3: dec y # [+]
  let w = (y + y div 4 - y div 100 + y div 400 + t[month.int - 1] + day.int) mod 7 #0 = domenica. # [+]
  result = uint8(if w == 0: 7 else: w) #convenzione libreria: 1 = lunedi .. 7 = domenica. # [+]

proc getTemperatureX100*(self: var Ds3231): int16 = #reg 0x11 = parte intera (con segno), 0x12 bit7:6 = quarti di grado. # [+]
  self.readRegisters(0x11, 2) # [+]
  let # [+]
    whole = cast[int8](self.rawArrayData[18]).int16 # [+]
    quarters = int16(self.rawArrayData[19] shr 6) # [+]
  result = whole * 100 + quarters * 25 #es: -0.25 C -> MSB=0xFF (-1), quarti=3 -> -100+75 = -25. # [+]

proc getTemperature*(self: var Ds3231): float32 = #la misura si aggiorna da sola ogni 64 s. # [+]
  result = float32(self.getTemperatureX100()) / 100.0'f32 # [+]

proc forceTempConversion*(self: var Ds3231; maxPolls: int = 2000): bool = #true = conversione completata. # [+]
  var n = 0 # [+]
  while (self.readReg(0x0F) and 0x04) == 0x04: #aspetta BSY = 0 (il chip non sta già convertendo). # [+]
    inc n # [+]
    if n > maxPolls: return false # [+]
  self.writeReg(0x0E, self.readReg(0x0E) or 0x20) #CONV = 1: avvia la conversione. # [+]
  n = 0 # [+]
  while (self.readReg(0x0E) and 0x20) == 0x20: #CONV torna a 0 a conversione finita (circa 200 ms max). # [+]
    inc n # [+]
    if n > maxPolls: return false # [+]
  result = true # [+]

proc getOscStopFlag*(self: var Ds3231): bool = #OSF = 1: l'oscillatore si è fermato (prima accensione, batteria scarica...). # [+]
  result = (self.readReg(0x0F) and 0x80) == 0x80 # [+]

proc clearOscStopFlag*(self: var Ds3231) = #scrivere 1 su OSF/A2F/A1F non li cambia: così si azzera solo OSF. # [+]
  self.writeReg(0x0F, (self.readReg(0x0F) or 0x03) and 0x7F) # [+]

proc set32kHz*(self: var Ds3231; enable: bool = true) = #EN32kHz = bit3 del registro 0x0F. # [+]
  var st = self.readReg(0x0F) or 0x83 #i flag a 1 = "non toccare". # [+]
  if enable: st = st or 0x08 # [+]
  else: st = st and not 0x08'u8 # [+]
  self.writeReg(0x0F, st) # [+]

proc setSquareWave*(self: var Ds3231; freq: SqwFreq = Sqw1Hz; batteryBacked: bool = false) = #INTCN = 0: il pin diventa onda quadra (gli allarmi non lo pilotano più). # [+]
  var ctrl = self.readReg(0x0E) and not (0x40'u8 or 0x18'u8 or 0x04'u8) #azzera BBSQW, RS2:RS1, INTCN. # [+]
  ctrl = ctrl or (uint8(ord(freq)) shl 3) # [+]
  if batteryBacked: ctrl = ctrl or 0x40 #onda quadra anche a batteria. # [+]
  self.writeReg(0x0E, ctrl) # [+]

proc disableSquareWave*(self: var Ds3231) = #INTCN = 1: il pin INT/SQW resta alto (open drain) finché non scatta un allarme. # [+]
  self.writeReg(0x0E, self.readReg(0x0E) or 0x04) # [+]

proc getAgingOffset*(self: var Ds3231): int8 = #valore con segno: positivo = rallenta, negativo = accelera (circa 0.1 ppm per passo a 25 C). # [+]
  result = cast[int8](self.readReg(0x10)) # [+]

proc setAgingOffset*(self: var Ds3231; offset: int8; applyNow: bool = true) = # [+]
  self.writeReg(0x10, cast[uint8](offset)) # [+]
  if applyNow: discard self.forceTempConversion() #il nuovo valore vale dalla prossima conversione. # [+]

proc setAlarm1*(self: var Ds3231; mode: Alarm1Mode; seconds: uint8 = 0; minutes: uint8 = 0; hours: uint8 = 0; dayDate: uint8 = 1; enableInt: bool = true) = # [+]
  #hours sempre 0..23: viene convertita nel formato in cui lavora l'orologio (12h o 24h). # [+]
  let clockFormat = if (self.readReg(0x02) and 0x40) == 0x40: H12 else: H24 # [+]
  var # [+]
    s = self.uint8ToBCD(seconds) # [+]
    m = self.uint8ToBCD(minutes) # [+]
    h = self.hoursFrom24(hours, clockFormat) # [+]
    d = self.uint8ToBCD(dayDate) # [+]
  case mode #bit7 di ogni registro = A1Mx (1 = "non confrontare"), bit6 del giorno = DY/DT. # [+]
  of A1EverySecond: # [+]
    s = s or 0x80; m = m or 0x80; h = h or 0x80; d = d or 0x80 # [+]
  of A1MatchSec: # [+]
    m = m or 0x80; h = h or 0x80; d = d or 0x80 # [+]
  of A1MatchMinSec: # [+]
    h = h or 0x80; d = d or 0x80 # [+]
  of A1MatchHourMinSec: # [+]
    d = d or 0x80 # [+]
  of A1MatchDateHourMinSec: discard #DY/DT = 0 -> giorno del mese. # [+]
  of A1MatchDayHourMinSec: # [+]
    d = d or 0x40 #DY/DT = 1 -> giorno della settimana. # [+]
  self.rawArrayData[8] = s # [+]
  self.rawArrayData[9] = m # [+]
  self.rawArrayData[10] = h # [+]
  self.rawArrayData[11] = d # [+]
  self.writeRegisters(0x07, 4) # [+]
  self.clearAlarm(Alarm1) #eventuale flag vecchio. # [+]
  self.setAlarmInterrupt(Alarm1, enableInt) # [+]

proc setAlarm2*(self: var Ds3231; mode: Alarm2Mode; minutes: uint8 = 0; hours: uint8 = 0; dayDate: uint8 = 1; enableInt: bool = true) = # [+]
  let clockFormat = if (self.readReg(0x02) and 0x40) == 0x40: H12 else: H24 # [+]
  var # [+]
    m = self.uint8ToBCD(minutes) # [+]
    h = self.hoursFrom24(hours, clockFormat) # [+]
    d = self.uint8ToBCD(dayDate) # [+]
  case mode # [+]
  of A2EveryMinute: # [+]
    m = m or 0x80; h = h or 0x80; d = d or 0x80 # [+]
  of A2MatchMin: # [+]
    h = h or 0x80; d = d or 0x80 # [+]
  of A2MatchHourMin: # [+]
    d = d or 0x80 # [+]
  of A2MatchDateHourMin: discard # [+]
  of A2MatchDayHourMin: # [+]
    d = d or 0x40 # [+]
  self.rawArrayData[12] = m # [+]
  self.rawArrayData[13] = h # [+]
  self.rawArrayData[14] = d # [+]
  self.writeRegisters(0x0B, 3) # [+]
  self.clearAlarm(Alarm2) # [+]
  self.setAlarmInterrupt(Alarm2, enableInt) # [+]

proc checkAlarm*(self: var Ds3231; alarm: DsAlarm): bool = #il flag si alza anche con interrupt disabilitato (polling). # [+]
  let mask: uint8 = if alarm == Alarm1: 0x01 else: 0x02 # [+]
  result = (self.readReg(0x0F) and mask) == mask # [+]

proc clearAlarm*(self: var Ds3231; alarm: DsAlarm) = #azzera solo il flag richiesto (gli altri scritti a 1 = invariati). # [+]
  let mask: uint8 = if alarm == Alarm1: 0x01 else: 0x02 # [+]
  self.writeReg(0x0F, (self.readReg(0x0F) or 0x83) and not mask) # [+]

proc setAlarmInterrupt*(self: var Ds3231; alarm: DsAlarm; enable: bool = true) = #A1IE/A2IE; abilitando mette anche INTCN = 1. # [+]
  let mask: uint8 = if alarm == Alarm1: 0x01 else: 0x02 # [+]
  var ctrl = self.readReg(0x0E) # [+]
  if enable: ctrl = ctrl or mask or 0x04 # [+]
  else: ctrl = ctrl and not mask # [+]
  self.writeReg(0x0E, ctrl) # [+]
# <<< MOD 27
# ----- END Public Procedures --------

# ----- Private Procedures ------------
proc readRegisters(self: var Ds3231; register: uint8; numRegRead: uint8): bool {.inline, discardable.} = #modificato Ver 0.9.0 ritorna esito. # [~]
  #echo("Vado a leggere  Registri...")
  # [~] discard writeBlocking(self.i2c, self.ds3231addr, register.addr, 1, true)
  # [~] discard readBlocking(self.i2c, self.ds3231addr, self.rawArrayData[register+1].addr, numRegRead, false)
  let n = min(numRegRead.int, 0x13 - register.int) #al massimo fino al registro 0x12. # [+]
  if n <= 0: return false # [+]
  if writeBlocking(self.i2c, self.ds3231addr, register.addr, 1, true) < 0: return false # [~]
  result = readBlocking(self.i2c, self.ds3231addr, self.rawArrayData[register+1].addr, csize_t(n), false) == n # [~]
  #echo("Registri --> ", self.rawArrayData)

proc writeRegisters(self: Ds3231; register: uint8; numRegWrite: uint8)  {.inline.} = #modificato Ver 0.2.0 ora quanti e quali registri.
  #echo("Scrivo ", numRegWrite, " Resistri...")
  var buf: array[20, uint8] # [+]
  let n = min(numRegWrite.int, 0x13 - register.int) # [+]
  if n <= 0: return # [+]
  buf[0] = register #primo byte = indirizzo del registro. # [+]
  for i in 0 ..< n: # [+]
    buf[i + 1] = self.rawArrayData[register.int + 1 + i] # [+]
  discard writeBlocking(self.i2c, self.ds3231addr, buf[0].addr, csize_t(n + 1), false) # [~]

proc bcdToUint8(self: Ds3231; data: uint8): uint8  {.inline.} = #converte il dato in bcd in uint8
  let unity: uint8 = data and 0x0F #spezza in due il dato qui parte unità.
  let decim: uint8 = ((data and 0xF0) shr 4)*10 #qui parte decine sposto 4 posizioni e x10.
  result = decim + unity

proc uint8ToBCD(self: Ds3231; data: uint8): uint8 = #conversione bcd in uint8.
  let unity: uint8 = data mod 10 #prende solo la parte delle unita.
  let decim: uint8 = data div 10 #prende la prima cifra e scarta la seconda in caso di 0 div 10 = 0).
  result = (decim shl 4) or unity #spaosta di 4 bit le decine e poi fa Or con le unità

proc writeData(self: var Ds3231) = #scrive i dati sul dispositivo correttamente.
  self.writeRegisters(0x00, 7) #secondi..anno. # [~]

proc readReg(self: var Ds3231; register: uint8): uint8 = #legge UN registro (aggiorna anche la cache) e lo ritorna. # [+]
  self.readRegisters(register, 1) # [+]
  result = self.rawArrayData[register + 1] # [+]

proc writeReg(self: var Ds3231; register: uint8; value: uint8) = #scrive UN registro (aggiorna anche la cache). # [+]
  self.rawArrayData[register + 1] = value # [+]
  self.writeRegisters(register, 1) # [+]

proc encodeHours(self: Ds3231; hours: uint8; format: HFormat; amPm: HMode): uint8 = #ore -> byte del registro 0x02. # [+]
  if format == H24: # [+]
    result = self.uint8ToBCD(hours) and 0x3F #bit6 = 0. # [+]
  else: # [+]
    result = (self.uint8ToBCD(hours) and 0x1F) or 0x40 #bit6 = 1 (H12). # [+]
    if amPm == PM: result = result or 0x20 #bit5 = PM. # [+]

proc hoursTo24(self: Ds3231; raw: uint8): uint8 = #byte del registro ore (12h o 24h) -> ora 0..23. # [+]
  if (raw and 0x40) == 0: # [+]
    result = self.bcdToUint8(raw and 0x3F) # [+]
  else: # [+]
    let h = self.bcdToUint8(raw and 0x1F) # [+]
    let pm = (raw and 0x20) == 0x20 # [+]
    if h == 12: result = (if pm: 12'u8 else: 0'u8) #12 AM = mezzanotte, 12 PM = mezzogiorno. # [+]
    else: result = (if pm: h + 12 else: h) # [+]

proc hoursFrom24(self: Ds3231; h24: uint8; format: HFormat): uint8 = #ora 0..23 -> byte del registro ore nel formato voluto. # [+]
  if format == H24: # [+]
    result = self.encodeHours(h24, H24, AM) # [+]
  elif h24 == 0: # [+]
    result = self.encodeHours(12, H12, AM) # [+]
  elif h24 < 12: # [+]
    result = self.encodeHours(h24, H12, AM) # [+]
  elif h24 == 12: # [+]
    result = self.encodeHours(12, H12, PM) # [+]
  else: # [+]
    result = self.encodeHours(h24 - 12, H12, PM) # [+]
# <<< MOD 31

# ----- END Private Procedures ------------


when isMainModule:
  import picostdlib
  import picostdlib/pico/[stdio]
  stdioInitAll()
  let
    sda = 2.Gpio
    scl = 3.Gpio
    blk = i2c1

  discard init(blk, 100_000)
  sda.setFunction(I2C); sda.pullUp()
  scl.setFunction(I2C); scl.pullUp()

  sleepMs(1500)
  echo("Inizializzo DS3231...")
  echo(fmt"----------> Version Lib = {ds3231Ver} <----------")
  var ds = initDs3231(blk)
  # >>> MOD 32 - demo: presenza chip, flag OSF, temperatura, getDateTime().
  echo(fmt"DS3231 presente: {ds.isPresent}") # [+]
  if ds.getOscStopFlag(): # [+]
    echo("ATTENZIONE: oscillatore fermato (OSF=1), l'ora potrebbe essere sbagliata!") # [+]
    #ds.setTimeData("12:00:00#2026-11-30") #rimette ora/data (giorno sett. calcolato)... # [+]
    #ds.clearOscStopFlag()                  #...e azzera il flag. # [+]
  #ds.setAlarm2(A2EveryMinute, enableInt = false) #prova allarme 2 in polling. # [+]
  # <<< MOD 32
  #ds.setTime(1,2,3, H12, AM)
  #ds.setDate(4,5,6,25)
  #ds.setTime("12:14:33")
  #ds.setDate("2025-05-27", 2)
  #ds.setValues()
  #ds.setFormat(H24)
  echo("Raw Reg Init --> ", ds.rawArrayData)
  while true:
    echo(fmt"TIME: {ds.getHours():02}:{ds.getMinutes():02}:{ds.getSeconds():02}")
    echo(fmt"DATE: {ds.getDay()} - {ds.getMonthDay()}/{ds.getMonth()}/{2000 + ds.getYear()}")
    echo(fmt"Format Hours: {ds.getFormat()}")
    echo("-----------------------------------------------")
    echo(fmt"With GetTime(): {ds.getTime()}")
    echo(fmt"With GetDate(): {ds.getDate()}")
    # >>> MOD 33 - nuove letture nella demo.
    let dt = ds.getDateTime() # [+]
    echo(fmt"With GetDateTime(): {dt.hours:02}:{dt.minutes:02}:{dt.seconds:02}  {dt.monthDay:02}/{dt.month:02}/{dt.year}  (gg sett. {dt.weekDay})") # [+]
    let t = ds.getTemperatureX100() # [+]
    let segno = if t < 0: "-" else: "" # [+]
    echo(fmt"Temperatura: {segno}{abs(t) div 100}.{abs(t) mod 100:02} C") # [+]
    #if ds.checkAlarm(Alarm2): # [+]
    #  echo("ALLARME 2!") # [+]
    #  ds.clearAlarm(Alarm2) # [+]
    # <<< MOD 33
    echo("-----------------------------------------------")
    echo("Raw Reg Init --> ", ds.rawArrayData)
    echo("-----------------------------------------------")
    if ds.getMinutes() == 3:
      echo("BLOCCO CONTO")
      ds.setEnable(false)
    #echo("Seconds: ", ds.getSeconds())
    #echo("Minutes: ", ds.getMinutes())
    #echo("Hours: ", ds.getHours())
    #echo("RawReg--> ", ds.rawArrayData)
    #ds.enableDevice(true)
    sleepMs(500)
