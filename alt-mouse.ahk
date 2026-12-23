#Requires AutoHotkey v2.0
#SingleInstance Force

/*
    Alt + คีย์บอร์ด = ใช้เมาส์ได้ทั้งการขยับและคลิก
    ------------------------------------------------------------
    กด Alt (ซ้ายหรือขวาก็ได้) ค้างไว้ = เข้าโหมดเมาส์

      Alt + ลูกศร                ขยับเมาส์ เริ่มช้าแล้วค่อย ๆ เร่งเมื่อกดค้าง
      Alt + Shift + ลูกศร        โหมดละเอียด (ช้าไว้เล็ง)
      Alt + Ctrl  + ลูกศร        โหมดเร็ว
      กดลูกศร 2 ทิศพร้อมกัน      เดินทแยง เช่น Alt + ขวา + ลง
      Alt + Space แตะ 1 ครั้ง     คลิกซ้าย
      Alt + Space แตะ 2 ครั้ง     คลิกขวา
      Alt + Space กดค้าง          กดปุ่มซ้ายค้างไว้ = ลาก/คลิกค้าง (ปล่อย Space = ปล่อยปุ่ม)

    ปล่อย Alt = ออกจากโหมดเมาส์ทันที
    ตอนไม่กด Alt: ลูกศร, Space และ Alt+ปุ่มอื่น (เช่น Alt+Tab, Alt+F4)
    ทำงานตามปกติทุกอย่าง ใช้พิมพ์งานได้ตามเดิม
*/

; ================= ตั้งค่าความเร็วและการคลิก (ปรับได้ตามใจ) =================
baseSpeed   := 170    ; ความเร็วเริ่มต้นตอนเพิ่งกดลูกศร (พิกเซล/วินาที)
maxSpeed    := 1500   ; ความเร็วสูงสุดเมื่อกดค้างจนเร่งเต็มที่ (พิกเซล/วินาที)
rampTime    := 0.45   ; วินาทีที่ใช้ไต่จากความเร็วเริ่มต้นเกือบถึงสูงสุด
slowScale   := 0.28   ; ตัวคูณตอนกด Shift ค้าง (โหมดละเอียด)
fastScale   := 2.4    ; ตัวคูณตอนกด Ctrl ซ้ายค้าง (โหมดเร็ว)
tickMs      := 10     ; คาบการขยับ (มิลลิวินาที) Windows จะเรียกรวม ๆ ราว 64 ครั้ง/วินาที

holdMs      := 230    ; กด Space ค้างเกินกี่ ms ถึงเริ่ม "กดปุ่มซ้ายค้าง" (ลาก)
doubleTapMs := 260    ; ระยะเวลารอ (ms) หลังปล่อย Space ครั้งแรก เพื่อดูว่าแตะสองครั้งไหม
; ==========================================================================

tau := rampTime / 3.0

; จอใหญ่กว่า 1920 px ปรับความเร็วตามสัดส่วนอัตโนมัติ
resScale  := Max(1.0, A_ScreenWidth / 1920.0)
baseSpeed *= resScale
maxSpeed  *= resScale

qpcFreq := 0
DllCall("QueryPerformanceFrequency", "Int64*", &qpcFreq := 0)

; --- สถานะการขยับเมาส์ ---
moveRunning := false
startQpc    := 0
lastQpc     := 0
accX        := 0.0
accY        := 0.0
ptBuf       := Buffer(8, 0)   ; พิกัดเมาส์ (POINT: x, y)

; --- สถานะการคลิกด้วย Space ---
clickState := "idle"          ; idle | down | pending | drag | second
clickArmed := false           ; true = ยังอยู่ในโหมด Alt (กันคลิกค้างหลังปล่อย Alt)

; ขอความละเอียดเวลาระดับ 1 ms (ช่วยให้ Sleep/Timer ละเอียดขึ้นในบางเครื่อง)
DllCall("winmm\timeBeginPeriod", "UInt", 1)
OnExit(ExitScript)
ExitScript(*) {
    global clickState
    ; กันปุ่มซ้ายค้างถ้าปิดสคริปต์ระหว่างลาก
    if (clickState = "drag")
        LeftUp()
    DllCall("winmm\timeEndPeriod", "UInt", 1)
    return 0
}

A_IconTip := "Alt+ลูกศร=ขยับเมาส์ | Alt+Space=คลิก/กดค้าง/แตะ 2 ครั้ง=คลิกขวา"

; ===================== ปุ่มลัด: Alt + ลูกศร =====================
<!Left::
<!Right::
<!Up::
<!Down::
>!Left::
>!Right::
>!Up::
>!Down::
{
    StartMove()
}

; ===================== ปุ่มลัด: Alt + Space =====================
!Space::
{
    HandleSpace()
}

; ถ้าปล่อย Alt ระหว่างกด Space ค้าง/รอคลิก ให้ยกเลิกทันที
~*LAlt up::CancelClick()
~*RAlt up::CancelClick()

; ---------------------------------------------------------------
;                    ส่วนขยับเมาส์ด้วยลูกศร
; ---------------------------------------------------------------
StartMove() {
    global moveRunning, startQpc, lastQpc, accX, accY, tickMs
    if moveRunning
        return
    moveRunning := true
    accX := 0.0
    accY := 0.0
    DllCall("QueryPerformanceCounter", "Int64*", &startQpc := 0)
    lastQpc := startQpc
    SetTimer(MoveTick, tickMs)
    MoveTick()
}

StopMove() {
    global moveRunning, accX, accY
    if !moveRunning
        return
    moveRunning := false
    accX := 0.0
    accY := 0.0
    SetTimer(MoveTick, 0)
}

MoveTick() {
    global moveRunning, startQpc, lastQpc, accX, accY, ptBuf, qpcFreq
    global baseSpeed, maxSpeed, tau, slowScale, fastScale

    ; ปล่อย Alt แล้ว หรือไม่มีลูกศรค้าง -> หยุด
    if !(GetKeyState("LAlt", "P") || GetKeyState("RAlt", "P")) {
        StopMove()
        return
    }
    dx := (GetKeyState("Right", "P") ? 1 : 0) - (GetKeyState("Left", "P") ? 1 : 0)
    dy := (GetKeyState("Down", "P") ? 1 : 0) - (GetKeyState("Up", "P") ? 1 : 0)
    if (dx = 0 && dy = 0) {
        StopMove()
        return
    }

    ; เวลาจริงที่ผ่านไปในแต่ละรอบ
    now := 0
    DllCall("QueryPerformanceCounter", "Int64*", &now)
    dt := (now - lastQpc) / qpcFreq
    lastQpc := now
    if (dt <= 0)
        return
    if (dt > 0.05)        ; กันเมาส์กระโดดไกลถ้าเครื่องสะดุดนาน
        dt := 0.05
    elapsed := (now - startQpc) / qpcFreq

    ; เดินทแยง: ลดความเร็วลง √2 เพื่อให้ความเร็วรวมเท่าเดินตรง
    dirScale := (dx != 0 && dy != 0) ? 0.7071067811865476 : 1.0

    ; Shift = ละเอียด, Ctrl ซ้าย = เร็ว
    ; ถ้ากด Alt ขวาค้างและมี Ctrl ซ้ายติดมา (AltGr ของบางภาษา) ไม่ต้องเร่งความเร็ว
    keyScale := 1.0
    if (GetKeyState("LCtrl", "P") && !GetKeyState("RAlt", "P"))
        keyScale := fastScale
    else if GetKeyState("Shift", "P")
        keyScale := slowScale

    ; ความเร็วยิ่งกดค้างยิ่งเพิ่มขึ้นแบบนุ่มนวล (เริ่ม baseSpeed -> ใกล้ maxSpeed)
    ramp := 1.0 - Exp(-elapsed / tau)
    speed := (baseSpeed + (maxSpeed - baseSpeed) * ramp) * keyScale

    ; สะสมระยะทางเป็นทศนิยม แล้วปัดเฉพาะส่วนที่เต็มพิกเซล
    ; ทำให้ขยับได้ทีละ 1 พิกเซลอย่างต่อเนื่อง ไม่กระตุก
    accX += dx * dirScale * speed * dt
    accY += dy * dirScale * speed * dt

    stepX := (accX >= 0) ? Floor(accX) : Ceil(accX)
    stepY := (accY >= 0) ? Floor(accY) : Ceil(accY)
    accX -= stepX
    accY -= stepY

    if (stepX = 0 && stepY = 0)
        return

    if !DllCall("GetCursorPos", "Ptr", ptBuf)
        return
    cx := NumGet(ptBuf, 0, "Int")
    cy := NumGet(ptBuf, 4, "Int")
    DllCall("SetCursorPos", "Int", cx + stepX, "Int", cy + stepY)
}

; ---------------------------------------------------------------
;                 ส่วนคลิก/ลากเมาส์ด้วย Alt+Space
; ---------------------------------------------------------------
HandleSpace() {
    global clickState, holdMs, doubleTapMs

    if (clickState = "idle") {
        ; ----- กด Space ครั้งแรก -----
        clickState := "down"
        SetTimer(OnHoldReached, -holdMs)
        KeyWait "Space"                      ; รอจนกว่าจะปล่อย Space
        SetTimer(OnHoldReached, 0)

        if (clickState = "drag") {
            ; กดค้างแล้วปล่อย = จบการลาก/คลิกค้าง
            LeftUp()
            clickState := "idle"
        } else if (clickState = "down") {
            ; ปล่อยก่อนถึงเวลากดค้าง = อาจเป็นคลิกซ้าย หรือแตะสองครั้ง
            clickState := "pending"
            SetTimer(OnDoubleTapTimeout, -doubleTapMs)
        }
        ; ถ้า clickState ถูกเปลี่ยนเป็น idle ไปแล้ว (ปล่อย Alt) ก็ไม่ต้องทำอะไร

    } else if (clickState = "pending") {
        ; ----- กด Space ครั้งที่สองภายในเวลาที่กำหนด = คลิกขวา -----
        SetTimer(OnDoubleTapTimeout, 0)
        clickState := "second"
        KeyWait "Space"
        if (clickState = "second") {
            RightClick()
            clickState := "idle"
        }
    }
    ; สถานะอื่น (auto-repeat ฯลฯ) ไม่ต้องทำอะไร
}

OnHoldReached() {
    global clickState
    if (clickState != "down")
        return
    if !IsAltDown() {
        CancelClick()
        return
    }
    clickState := "drag"
    LeftDown()                               ; กดปุ่มซ้ายค้างไว้
}

OnDoubleTapTimeout() {
    global clickState
    if (clickState != "pending")
        return
    clickState := "idle"
    if IsAltDown()
        LeftClick()                          ; แตะครั้งเดียว = คลิกซ้าย
}

CancelClick() {
    global clickState
    if IsAltDown()
        return                               ; ยังมี Alt อีกตัวกดค้างอยู่
    switch clickState {
        case "drag":
            LeftUp()
        case "pending":
            SetTimer(OnDoubleTapTimeout, 0)
    }
    clickState := "idle"
}

IsAltDown() {
    return GetKeyState("LAlt", "P") || GetKeyState("RAlt", "P")
}

; ----- ส่งเหตุการณ์เมาส์จริง (ปุ่มซ้าย/ขวา down/up) -----
SendMouseFlags(flags) {
    DllCall("mouse_event", "UInt", flags, "UInt", 0, "UInt", 0, "UInt", 0, "UPtr", 0)
}
LeftDown()  => SendMouseFlags(0x0002)
LeftUp()    => SendMouseFlags(0x0004)
RightDown() => SendMouseFlags(0x0008)
RightUp()   => SendMouseFlags(0x0010)

LeftClick() {
    LeftDown()
    LeftUp()
}

RightClick() {
    RightDown()
    RightUp()
}
