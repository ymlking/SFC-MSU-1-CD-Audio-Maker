; ==============================================================================
; ★ 动态 LRC 三行全屏歌词处理引擎 (纯硬件 DMA 极速打字机架构) ★
; ==============================================================================
!dp_LyricPtr = $25    

ProcessLyrics:
    rep #$20
    
.DoCheck:
    lda [!dp_LyricPtr]
    sta ScratchMath     
    lda CurrentLyricIdx
    cmp ScratchMath     
    bcc .Continue
    jmp .Ret
    
.Continue:
    lda CurrentLyricIdx
    sta ScratchMath     
    asl a       
    clc
    adc ScratchMath     
    asl a       
    clc
    adc ScratchMath     
    clc
    adc #$0002
    tay
    
    lda [!dp_LyricPtr], y
    cmp CurrentTotalSec
    bcc .Trigger        
    bne .Ret            
    
    iny
    iny
    lda [!dp_LyricPtr], y
    cmp SubSecCounter
    bcc .Trigger        
    beq .Trigger        
    bra .Ret            
    
.Trigger:
    lda CurrentLyricIdx
    inc a
    sta CurrentLyricIdx
    
    lda LyricEnabled
    beq .Ret
    
    jsr DoUnpackAllThree
    
    lda #$0001
    sta UpdateLyricUI   
    
.Ret:
    rts

; ==============================================================================
; ★ 极速三行显存注入 (扩容版：每行 24 字 / 1536 字节，Tile 736..1023)
; ==============================================================================
VBlank_UpdateLyric:
    cmp #$FFFF
    beq .ClearMiddleOnly
    cmp #$FFFE
    beq .ClearAllThree  
    
    ldx #$2700          ; 顶行 VRAM 地址 (Tile 736..831)
    ldy #$0000          ; WRAM Base 顶行
    jsr DrawOneLyricLineFromWRAM
    
    ldx #$2A00          ; 中行 VRAM 地址 (Tile 832..927)
    ldy #$0600          ; WRAM Base 中行
    jsr DrawOneLyricLineFromWRAM
    
    ldx #$2D00          ; 底行 VRAM 地址 (Tile 928..1023)
    ldy #$0C00          ; WRAM Base 底行
    jsr DrawOneLyricLineFromWRAM
    rts

.ClearMiddleOnly:
    ldx #$2A00
    jsr ClearSingleLine
    rts

.ClearAllThree:
    ldx #$2700
    jsr ClearSingleLine
    ldx #$2A00
    jsr ClearSingleLine
    ldx #$2D00
    jsr ClearSingleLine
    rts
    
ClearSingleLine:
    sep #$20
    lda #$80
    sta $2115
    rep #$20
    txa
    sta $2116
    lda #$1809
    sta $4300
    lda #ZeroWord
    sta $4302
    sep #$20
    lda #ZeroWord>>16
    sta $4304
    rep #$20
    lda #$0600          
    sta $4305
    sep #$20
    lda #$01
    sta $420B
    rep #$20
    rts

DrawOneLyricLineFromWRAM:
    sep #$20
    lda #$80
    sta $2115
    rep #$20
    txa
    sta $2116
    lda #$1801
    sta $4300
    tya
    sta $4302           
    sep #$20
    lda #$7F
    sta $4304           
    rep #$20
    lda #$0600          
    sta $4305
    sep #$20
    lda #$01
    sta $420B
    rep #$20
    rts

; ==============================================================================
; ★ 幕后英雄：解包程序组 (彻底淘汰 CPU，启用 DMA 瞬间解包)
; ==============================================================================
DoUnpackAllThree:
    jsr ClearWRAMBuffers
    
    ; --- 顶行抓取：当前索引 - 2 (过去式) ---
    lda CurrentLyricIdx
    sec
    sbc #$0002          
    ldx #$0000
    jsr UnpackOneLine
    
    ; --- 中行抓取：当前索引 - 1 (正在唱的这句) ---
    lda CurrentLyricIdx
    sec                 
    sbc #$0001          
    ldx #$0600
    jsr UnpackOneLine
    
    ; --- 底行抓取：当前索引 (下一句等待区) ---
    lda CurrentLyricIdx 
    ldx #$0C00
    jsr UnpackOneLine
    
    rts

ClearWRAMBuffers:
    rep #$20
    lda #$0000
    sta $2181           ; 设置 WRAM 地址为 $0000
    sep #$20
    lda #$01
    sta $2183           ; 设置 WRAM Bank 为 $7F 的映射位 (Bit 0 = 1)
    
    lda #$08            ; DMA Mode: 固定源地址 (不断重复读取 ZeroWord)
    sta $4300
    lda #$80            ; Dest: $2180 (WRAM 数据端口)
    sta $4301
    
    rep #$20
    lda #ZeroWord
    sta $4302           ; Source: ZeroWord
    sep #$20
    lda #ZeroWord>>16
    sta $4304
    
    rep #$20
    lda #$1200          ; 传输量: 4608 字节 ($1200)
    sta $4305
    
    sep #$20
    lda #$01
    sta $420B           ; ★ 发射！瞬间清屏完毕
    rep #$20
    rts

UnpackOneLine:
    rep #$20
    bmi .LocalRet       ; 如果小于 0，就近跳到下面的出口
    cmp [!dp_LyricPtr]
    bcc .StartUnpack    ; 如果在合法范围内，跳过出口，开始解压

.LocalRet:
    rts                 

.StartUnpack:
    phx                 ; 将 WRAM 基地址 (0000/0600/0C00) 压栈

    sta ScratchMath
    asl a
    clc
    adc ScratchMath
    asl a
    clc
    adc ScratchMath
    clc
    adc #$0002
    tay
    
    iny
    iny
    iny
    iny
    lda [!dp_LyricPtr], y
    sta $30             ; 存入绝对安全的 $30 空地
    iny
    iny
    sep #$20
    lda [!dp_LyricPtr], y
    sta $32
    rep #$20

    ldy #$0000
    lda [$30], y        ; 读 Word 1: WRAM 面单偏移     
    sta $34                 
    iny
    iny
    lda [$30], y        ; 读 Word 2: 数据长度
    beq .DoneUnpack     ; 如果是空行，直接收工
    sta ScratchMath     
    
    pla                 ; A = 刚才压入的基地址
    clc
    adc $34             ; A = 基地址 + 居中偏移量
    tax                 ; X 锁定全局目标 WRAM 地址！

    ; --- 配置 DMA 公共参数 ---
    sep #$20
    lda #$01
    sta $2183           ; WRAM Bank 为 $7F
    lda #$00
    sta $4300           ; DMA Mode: 源地址自增
    lda #$80
    sta $4301           ; 目标地址: WRAM 端口 ($2180)
    lda $32
    sta $4304           ; 源 Bank: 当前歌词所在 Bank
    
    ; =========================
    ; 1. 瞬间喷射：上半区数据
    ; =========================
    rep #$20
    txa                 
    sta $2181           ; 定位 WRAM 的上半区起点

    lda $30
    clc
    adc #$0004          ; 跨过 4 字节的头文件，直取像素数据
    sta $4302

    lda ScratchMath     ; 读取包长度
    sta $4305
    
    sep #$20
    lda #$01
    sta $420B           ; ★ 发射！

    ; =========================
    ; 2. 瞬间喷射：下半区数据
    ; =========================
    rep #$20
    txa                 ; 找回刚才的上半区地址
    clc
    adc #$0300          ; 直接跳到 768 字节后的下半区
    sta $2181           ; 定位 WRAM 的下半区起点

    lda $30
    clc
    adc #$0004
    clc
    adc ScratchMath     ; 数据起点 + 上半区长度 = 下半区起点
    sta $4302

    lda ScratchMath
    sta $4305
    
    sep #$20
    lda #$01
    sta $420B           ; ★ 发射！
    rep #$20
    rts

.DoneUnpack:
    pla                 
.Ret:
    rts