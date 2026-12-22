arch snes.cpu
lorom

org $000000
CurrentTrack:   skip 2  
JoypadHeld:     skip 2  
JoypadPress:    skip 2  
MsuState:       skip 1  
PlayState:      skip 2  
IndicatorColor: skip 2  
PlayMode:       skip 2  
UpdateModeUI:   skip 2  
FrameCount:     skip 2  
CurrentSec:     skip 2
CurrentMin:     skip 2
UpdateTimerUI:  skip 2
UpdateTrackUI:  skip 2
UpdateStateUI:  skip 2  
SubMs:          skip 2  
SubSecCounter:  skip 2  

CurrentTotalSec: skip 2
CurrentLyricIdx: skip 2
UpdateLyricUI:   skip 2
LyricMetaPtr:    skip 3
ScratchMath:     skip 2  
LyricEnabled:    skip 2
UpdateTilemapUI: skip 2  ; ★ Tilemap 擦除与还原信号触发器
LyricDelayTimer: skip 2  ; ★ 歌词延迟加载计时器 (错峰限行)

org $000040
Is50Hz:         skip 2  ; 0 = 60Hz(262行), 1 = 50Hz(312行)
ShowRegionUI:   skip 2  ; 0 = 默认隐藏, 1 = 显示右上角平台+刷新率 & 底部检测信息
UpdateRegionUI: skip 2  ; 1 = 本帧 VBlank 刷新标签与检测信息
CalibShort:     skip 2  ; 998号轨(0.25s) H-Blank 扫描线计数
CalibLong:      skip 2  ; 999号轨(0.75s) H-Blank 扫描线计数
CalibDelta:     skip 2  ; 净差值 (Long - Short)
CalibStatus:    skip 2  ; 00=OK, 01=998失败, 02=999失败, 03=下溢, 04=超常规区间
PlatformType:   skip 2  ; 0 = EMU(模拟器), 1 = REL(真机烧录卡), 2 = MIS(MiSTer)

COLOR_RED   = $001F     
COLOR_GREEN = $03E0     

org $008000
ZeroWord:  dw $0000

org $00FFC0
db "MSU-1 AUDIO PLAYER   "
db $20, $00, $00, $00, $00, $00, $00, $00, $00, $00

org $00FFE4
dw EmptyIRQ, EmptyIRQ, EmptyIRQ, EmptyIRQ, $0000, EmptyIRQ       
org $00FFF4
dw EmptyIRQ, $0000, EmptyIRQ, EmptyIRQ, ResetVector, EmptyIRQ    

org $008100
EmptyIRQ: rti       

ResetVector:
    sei                 
    clc
    xce                 
    rep #$38            
    ldx #$1FFF
    txs                 
    phk
    plb                 

    sep #$30            
    lda #$8F            
    sta $2100           
    stz $210D
    stz $210D
    stz $210E
    stz $210E
    stz $210F           
    stz $210F
    stz $2110           
    stz $2110

    jsr InitSPC
    jsr DetectSystemRegion

    lda #$05            
    sta $2105           
    lda #$08            
    sta $2133           
    lda #$00            
    sta $2108           
    lda #$10            
    sta $210B           
    lda #$80            
    sta $2115           

    rep #$30            
    lda #$0000
    sta $2116           
    ldx #$8000          
.clearVRAM:
    sta $2118
    dex
    bne .clearVRAM

    lda #$1010          
    sta $2116
    ldx #$0010          
    lda #$FFFF          
.solidTile:
    sta $2118
    dex
    bne .solidTile

    lda #$005C          
    sta $2116
    lda #$0002          
    sta $2118
    sta $2118
    lda #$007C          
    sta $2116
    lda #$0002          
    sta $2118
    sta $2118

    sep #$20            
    
    ; ★ 注入浅天蓝色背景 (Color 0)
    lda #$00            
    sta $2121
    lda #$63            
    sta $2122
    lda #$7E            
    sta $2122

    lda #$01            ; 调色盘 0, 颜色 1
    sta $2121           
    lda #$FF
    sta $2122
    lda #$7F            ; 纯白色 ($7FFF)
    sta $2122           

    ; ★ 注入绿色到 Palette 1, 2, 3
    lda #$05            
    sta $2121
    lda #$FF
    sta $2122
    lda #$03            
    sta $2122

    lda #$09            
    sta $2121
    lda #$FF
    sta $2122
    lda #$03            
    sta $2122

    lda #$0D            
    sta $2121
    lda #$FF
    sta $2122
    lda #$03            
    sta $2122

    rep #$20
    lda #$1020          ; ★ Tile 4 起始 ($1000 + 4 * 8)，扩容静态字模区至 620 Tile
    sta $2116           
    lda #$1801          
    sta $4300           
    lda #UIData_Tiles   
    sta $4302           
    sep #$20            
    lda #UIData_Tiles>>16 
    sta $4304           
    rep #$20            
    lda #(UIData_Tiles_End-UIData_Tiles) 
    sta $4305           
    sep #$20
    lda #$01
    sta $420B           

    rep #$20
    lda #$0000          
    sta $2116           
    lda #$1801          
    sta $4300           
    lda #UIData_Map     
    sta $4302           
    sep #$20            
    lda #UIData_Map>>16 
    sta $4304           
    rep #$20            
    lda #(UIData_Map_End-UIData_Map) 
    sta $4305           
    sep #$20
    lda #$01
    sta $420B           
    
    lda #$02            
    sta $212C           
    sta $212D           
    lda #$21            ; Bit 5 = V-IRQ 锁存 (270行), Bit 0 = 自动读取手柄
    sta $4200           

    rep #$20            
    lda #$0001
    sta CurrentTrack
    lda #$0000
    sta PlayState       
    sta PlayMode        
    sta UpdateModeUI    
    sta FrameCount
    sta CurrentSec
    sta CurrentMin
    sta UpdateTimerUI
    sta UpdateStateUI   
    lda #$0001
    sta UpdateTrackUI
    lda #COLOR_RED
    sta IndicatorColor  
    
    lda #$0000
    sta JoypadHeld      
    sta JoypadPress     
    sta SubMs           
    sta SubSecCounter
    sta CurrentTotalSec
    sta CurrentLyricIdx
    sta LyricEnabled
    sta UpdateTilemapUI
    sta LyricDelayTimer 
    sta ShowRegionUI    ; 默认隐藏刷新率标签与检测信息
    sta UpdateRegionUI
    
    lda CurrentTrack
    dec a
    sta ScratchMath
    asl a
    clc
    adc ScratchMath
    tax
    lda.l Lyric_Meta_Ptrs, x
    sta LyricMetaPtr
    sep #$20
    lda.l Lyric_Meta_Ptrs+2, x
    sta LyricMetaPtr+2
    rep #$20
    
    lda #$FFFF
    sta UpdateLyricUI

    sep #$20            
    lda #$00
    sta $2007           
    rep #$20            
    lda CurrentTrack
    sta $2004           
    sep #$20
    lda #$01
    sta MsuState        
    
MainLoop:
    sep #$20            
.WaitVBlankStart:
    lda $4212
    bpl .WaitVBlankStart 

    ; ★ Tilemap 切换 (歌词模式 / 原版 UI)
    rep #$20
    lda UpdateTilemapUI
    beq .SkipTilemap
    cmp #$0001
    beq .RestoreUI
    lda #$00C0          
    sta $2116
    lda #$1801
    sta $4300
    lda #Lyric_Tilemap
    sta $4302
    sep #$20
    lda #Lyric_Tilemap>>16
    sta $4304
    rep #$20
    lda #$0180          
    sta $4305
    sep #$20
    lda #$01
    sta $420B
    rep #$20
    lda #$0000
    sta UpdateTilemapUI
    jmp .SkipTilemap

.RestoreUI:
    lda #$00C0
    sta $2116
    lda #$1801
    sta $4300
    lda #UIData_Map+$0180 
    sta $4302
    sep #$20
    lda #UIData_Map>>16
    sta $4304
    rep #$20
    lda #$0180
    sta $4305
    sep #$20
    lda #$01
    sta $420B
    rep #$20
    lda #$0000
    sta UpdateTilemapUI
.SkipTilemap:

    rep #$20
    lda UpdateModeUI
    beq .SkipUIUpdate
    lda #$0000
    sta UpdateModeUI
    sep #$20
    lda #$80
    sta $2115
    rep #$20
    lda PlayMode
    and #$00FF
    asl a
    asl a
    asl a
    asl a
    tax
    lda #$02F4
    sta $2116
    lda.l ModeText_Maps, x
    sta $2118
    lda.l ModeText_Maps+2, x
    sta $2118
    lda.l ModeText_Maps+4, x
    sta $2118
    lda.l ModeText_Maps+6, x
    sta $2118
    lda #$0314
    sta $2116
    lda.l ModeText_Maps+8, x
    sta $2118
    lda.l ModeText_Maps+10, x
    sta $2118
    lda.l ModeText_Maps+12, x
    sta $2118
    lda.l ModeText_Maps+14, x
    sta $2118
.SkipUIUpdate:

    rep #$20
    lda UpdateTrackUI
    bne .DoTrackUI
    jmp .SkipTrackUI
.DoTrackUI:
    lda #$0000
    sta UpdateTrackUI
    sep #$20
    lda #$80
    sta $2115

    rep #$20
    lda CurrentTrack
    asl a
    tax
    lda #$0247          
    sta $2116
    lda.l NumberMaps_Top, x
    sta $2118
    lda #$0267          
    sta $2116
    lda.l NumberMaps_Bot, x
    sta $2118

    lda CurrentTrack    
    tax
    sep #$20
    lda.l TrackTotalMin, x
    rep #$20
    and #$00FF
    asl a
    tax
    lda #$01CB          
    sta $2116
    lda.l NumberMaps_Top, x
    sta $2118
    lda #$01EB          
    sta $2116
    lda.l NumberMaps_Bot, x
    sta $2118

    lda CurrentTrack    
    tax
    sep #$20
    lda.l TrackTotalSec, x
    rep #$20
    and #$00FF
    asl a
    tax
    lda #$01CD          
    sta $2116
    lda.l NumberMaps_Top, x
    sta $2118
    lda #$01ED          
    sta $2116
    lda.l NumberMaps_Bot, x
    sta $2118

    rep #$20
    lda LyricEnabled
    beq .DoArtistTitleDMA
    jmp .SkipTrackUI

.DoArtistTitleDMA:
    rep #$20
    lda #$2380          ; ★ 艺术家动态区 (Tile 624..679)
    sta $2116
    lda #$1801
    sta $4300
    lda CurrentTrack
    dec a
    asl a
    asl a
    tax
    lda.l Artist_GFX_Ptrs, x
    sta $4302
    lda.l Artist_GFX_Ptrs+2, x
    sep #$20
    sta $4304
    rep #$20
    lda #$0380          
    sta $4305
    sep #$20
    lda #$01
    sta $420B
    
    rep #$20
    lda #$2540          ; ★ 曲名动态区 (Tile 680..735)
    sta $2116
    lda #$1801
    sta $4300
    lda CurrentTrack
    dec a
    asl a
    asl a
    tax
    lda.l Title_GFX_Ptrs, x
    sta $4302
    lda.l Title_GFX_Ptrs+2, x
    sep #$20
    sta $4304
    rep #$20
    lda #$0380
    sta $4305
    sep #$20
    lda #$01
    sta $420B
.SkipTrackUI:

    rep #$20
    lda UpdateTimerUI
    beq .SkipTimerUI
    lda #$0000
    sta UpdateTimerUI
    sep #$20
    lda #$80
    sta $2115
    rep #$20
    lda CurrentMin
    asl a
    tax
    lda #$01C7          
    sta $2116
    lda.l NumberMaps_Top, x
    sta $2118
    lda #$01E7          
    sta $2116
    lda.l NumberMaps_Bot, x
    sta $2118

    lda CurrentSec
    asl a
    tax
    lda #$01C9          
    sta $2116
    lda.l NumberMaps_Top, x
    sta $2118
    lda #$01E9          
    sta $2116
    lda.l NumberMaps_Bot, x
    sta $2118
.SkipTimerUI:

    rep #$20
    lda UpdateStateUI
    beq .SkipStateUI
    lda #$0000
    sta UpdateStateUI
    sep #$20
    lda #$80
    sta $2115
    rep #$20
    lda PlayState
    and #$00FF
    asl a
    asl a
    asl a
    tax
    lda #$0257          
    sta $2116
    lda.l StateText_Maps, x
    sta $2118
    lda.l StateText_Maps+2, x
    sta $2118
    lda #$0277
    sta $2116
    lda.l StateText_Maps+4, x
    sta $2118
    lda.l StateText_Maps+6, x
    sta $2118
.SkipStateUI:

    ; ★ 右上角平台+刷新率标签 (EMU/REL/MIS 60HZ/50HZ) + 最后一行检测信息同步开关
    rep #$20
    lda UpdateRegionUI
    bne .DoRegionUI
    jmp .SkipRegionUI
.DoRegionUI:
    lda #$0000
    sta UpdateRegionUI
    sep #$20
    lda #$80
    sta $2115
    rep #$20
    lda ShowRegionUI
    beq .HideRegionUI

    lda PlatformType
    and #$0003
    asl a               ; 0=EMU, 2=REL, 4=MIS
    sta ScratchMath
    lda Is50Hz
    and #$0001
    ora ScratchMath     ; 0=EMU60, 1=EMU50, 2=REL60, 3=REL50, 4=MIS60, 5=MIS50
    asl a
    asl a
    asl a
    asl a               ; * 16 字节 (每项 8 words)
    tax
    lda #$005A          ; 右上角 Row 2, Col 26..29
    sta $2116
    lda.l RegionText_Maps, x
    sta $2118
    lda.l RegionText_Maps+2, x
    sta $2118
    lda.l RegionText_Maps+4, x
    sta $2118
    lda.l RegionText_Maps+6, x
    sta $2118
    lda #$007A          ; 右上角 Row 3, Col 26..29
    sta $2116
    lda.l RegionText_Maps+8, x
    sta $2118
    lda.l RegionText_Maps+10, x
    sta $2118
    lda.l RegionText_Maps+12, x
    sta $2118
    lda.l RegionText_Maps+14, x
    sta $2118
    jsr DrawCalibDebug  ; 最后一行显示检测信息
    bra .SkipRegionUI

.HideRegionUI:
    lda #$005A
    sta $2116
    stz $2118
    stz $2118
    stz $2118
    stz $2118
    lda #$007A
    sta $2116
    stz $2118
    stz $2118
    stz $2118
    stz $2118
    jsr ClearCalibDebug ; 清除最后一行检测信息
.SkipRegionUI:

    rep #$20
    lda UpdateLyricUI
    beq .SkipLyricUI
    pha             
    lda #$0000
    sta UpdateLyricUI
    pla             
    jsr VBlank_UpdateLyric
.SkipLyricUI:

    sep #$20
    lda #$03            
    sta $2121           
    lda IndicatorColor  
    sta $2122
    lda IndicatorColor+1
    sta $2122

    sep #$20
    lda #$0F
    sta $2100

.WaitAutoReadEnd:
    lda $4212
    and #$01
    bne .WaitAutoReadEnd 

    rep #$20            
    lda $4218           
    pha                 
    eor JoypadHeld
    and $4218           
    sta JoypadPress     
    pla                 
    sta JoypadHeld

    inc FrameCount

    jsr ProcessInput
    jsr ProcessMsu
    jsr ProcessTimer  

    ; ★ 错峰限行：延迟解压与上传歌词
    rep #$20
    lda LyricDelayTimer
    beq .NoDelay
    dec a
    sta LyricDelayTimer
    bne .NoDelay
    jsr DoUnpackAllThree
    lda #$0001
    sta UpdateLyricUI
.NoDelay:
    jsr ProcessLyrics   
.FrameDone:
    sep #$20
.WaitVBlankEnd:
    lda $4212
    bmi .WaitVBlankEnd  

    ; ★ 实时物理扫描线检测：检查是否扫过第 270 行 (Bit 7 = 1 表示 50Hz / 312 行)
    lda $4211
    rol a
    lda #$00
    rol a
    cmp Is50Hz
    beq .SameHz
    sta Is50Hz
    lda ShowRegionUI
    beq .SameHz
    lda #$01
    sta UpdateRegionUI
.SameHz:
    jmp MainLoop        

ProcessTimer:
    rep #$20
    lda PlayState
    cmp #$0001
    beq .CheckMsu       
    jmp .Ret            

.CheckMsu:
    sep #$20
    lda MsuState
    cmp #$02            
    beq .DoTimer        
    jmp .Ret16          

.DoTimer:
    rep #$20
    lda PlatformType
    and #$0003
    asl a               ; 0=EMU, 2=REL, 4=MIS
    sta ScratchMath
    lda Is50Hz
    and #$0001
    ora ScratchMath     ; 0=EMU60, 1=EMU50, 2=REL60, 3=REL50, 4=MIS60, 5=MIS50
    asl a               ; 字偏移: 0, 2, 4, 6, 8, 10
    tax
    lda SubMs
    clc
    adc.l RegionStep_Frac, x
    sta SubMs
    lda.l RegionStep_Int, x
    bcc .AddInt
    inc a

.AddInt:
    clc
    adc SubSecCounter
    sta SubSecCounter
    cmp #1000           
    bcc .Ret            

    sec
    sbc #1000           
    sta SubSecCounter

    lda CurrentTotalSec
    inc a
    sta CurrentTotalSec

    lda CurrentSec
    inc a
    cmp #$003C             
    bne .SaveSec
    lda #$0000          
    sta CurrentSec
    lda CurrentMin
    inc a
    sta CurrentMin
    bra .SkipSecUpdate  

.SaveSec:
    sta CurrentSec
.SkipSecUpdate:
    lda #$0001
    sta UpdateTimerUI   
.Ret:
    rts

.Ret16:
    rep #$20
    rts

; 索引顺序: [0]=EMU60, [1]=EMU50, [2]=REL60, [3]=REL50, [4]=MIS60, [5]=MIS50
RegionStep_Frac:
    dw $A3A7, $FF49, $A9DA, $D7F2, $A60F, $024C
RegionStep_Int:
    dw $0010, $0013, $0010, $0013, $0010, $0014

ProcessInput:
    rep #$20
    ; --- 按 X ($0040)：开关右上角平台+刷新率与最后一行检测信息 ---
    lda JoypadPress
    and #$0040
    beq .CheckStart
    lda ShowRegionUI
    eor #$0001
    sta ShowRegionUI
    lda #$0001
    sta UpdateRegionUI

.CheckStart:
    lda JoypadPress
    and #$1000          
    beq .CheckSelect
    
    lda LyricEnabled
    eor #$0001          
    sta LyricEnabled
    bne .EnableLyrics
.DisableLyrics:
    lda #$0001
    sta UpdateTilemapUI
    lda #$0001
    sta UpdateTrackUI   
    lda #$FFFF
    sta UpdateLyricUI   
    jmp .CheckSelect
.EnableLyrics:
    lda #$0002
    sta UpdateTilemapUI 
    lda CurrentLyricIdx
    beq .EnableDuringIntro
    lda #$0002             
    sta LyricDelayTimer   
    jmp .CheckSelect
.EnableDuringIntro:
    lda #$0002             
    sta LyricDelayTimer
    jmp .CheckSelect
    
.CheckSelect:
    rep #$20            
    lda JoypadPress
    and #$2000          
    beq .CheckA
    lda PlayMode
    inc a
    cmp #$0005          
    bcc .SaveMode
    lda #$0000          
.SaveMode:
    sta PlayMode
    lda #$0001
    sta UpdateModeUI    
    
.CheckA:
    rep #$20            
    lda JoypadPress
    and #$0080          
    beq .CheckB
    lda PlayState
    cmp #$0001
    beq .DoPause        
    cmp #$0002
    beq .DoResume       
.DoPlay:                
    lda #$0001          
    sta PlayState
    sta UpdateStateUI   
    jsr TriggerTrackLoad
    rts
.DoPause:
    lda #$0002
    sta PlayState       
    lda #$0001
    sta UpdateStateUI   
    lda #COLOR_RED      
    sta IndicatorColor
    sep #$20
    lda #$00            
    sta $2007
    rep #$20
    rts
.DoResume:
    lda #$0001
    sta PlayState       
    sta UpdateStateUI   
    lda #COLOR_GREEN    
    sta IndicatorColor
    sep #$20            
    lda #$01
    sta $2007
    lda #$02            
    sta MsuState
    rep #$20
    rts

.CheckB:
    rep #$20
    lda JoypadPress
    and #$8000          
    beq .CheckLeft
    jsr StopPlay_Soft   
    rts

.CheckLeft:
    rep #$20
    lda JoypadPress
    and #$0200          
    beq .CheckRight
    lda PlayMode        
    cmp #$0004
    beq .DoRandomSkip
    lda CurrentTrack
    dec a
    cmp #$0000
    bne .SaveLeft
    lda #MAX_TRACKS     
.SaveLeft:
    sta CurrentTrack
    jsr TriggerTrackLoad
    rts

.CheckRight:
    rep #$20
    lda JoypadPress
    and #$0100          
    beq .CheckUp
    lda PlayMode        
    cmp #$0004
    beq .DoRandomSkip
    lda CurrentTrack
    inc a
    cmp #MAX_TRACKS_LIMIT 
    bcc .SaveRight
    lda #$0001          
.SaveRight:
    sta CurrentTrack
    jsr TriggerTrackLoad
    rts

.DoRandomSkip:
    jsr GetNextRandomTrack  
    jsr TriggerTrackLoad
    rts

.CheckUp:
    rep #$20
    lda JoypadPress
    and #$0800          
    beq .CheckDown
    lda PlayMode        
    cmp #$0004
    beq .DoRandomSkip
    lda CurrentTrack
.WrapUp:
    cmp #$000B          
    bcs .DoSub10        
    clc
    adc #MAX_TRACKS     
    bra .WrapUp         
.DoSub10:
    sec
    sbc #$000A          
    sta CurrentTrack
    jsr TriggerTrackLoad
    rts

.CheckDown:
    rep #$20
    lda JoypadPress
    and #$0400          
    beq .DoneInput
    lda PlayMode        
    cmp #$0004
    beq .DoRandomSkip
    lda CurrentTrack
    clc
    adc #$000A          
.WrapDown:
    cmp #MAX_TRACKS_LIMIT 
    bcc .SaveDown       
    sec
    sbc #MAX_TRACKS     
    bra .WrapDown       
.SaveDown:
    sta CurrentTrack
    jsr TriggerTrackLoad
.DoneInput:
    rts

ProcessMsu:
    sep #$20
    lda MsuState
    beq .Return         
    cmp #$01
    beq .StateSeeking   
    cmp #$02
    beq .StatePlaying   
.Return:
    rts

.StateSeeking:
    lda $2000
    bit #$40            
    bne .Return
    rep #$20            
    lda PlayState
    cmp #$0001
    bne .GoIdle         
    
    sep #$20            
    lda #$01            
    sta $2007
    
    lda #$FF
    sta $2006           
    lda #$02
    sta MsuState        
    rep #$20
    lda #COLOR_GREEN
    sta IndicatorColor  
    rts

.GoIdle:
    sep #$20
    lda #$00
    sta MsuState
    rts

.StatePlaying:
    rep #$20
    lda PlayState
    cmp #$0001
    bne .Return
    sep #$20
    lda $2000
    bit #$10            
    bne .Return
    lda #$00
    sta MsuState        
    
    rep #$20
    lda PlayMode
    cmp #$0002          
    beq StopPlay_Soft
    cmp #$0003          
    beq .Trigger        
    cmp #$0004          
    beq .RandomTrack

.Sequential:            
    inc CurrentTrack
    lda CurrentTrack
    cmp #MAX_TRACKS_LIMIT 
    bcc .Trigger

    lda #$0001          
    sta CurrentTrack

    lda PlayMode
    cmp #$0000          
    beq .StopAfterWrap  
    bra .Trigger        

.StopAfterWrap:
    jsr TriggerTrackLoad
    jsr StopPlay_Soft    
    rts

.RandomTrack:
    jsr GetNextRandomTrack  
    bra .Trigger

.Trigger:
    jsr TriggerTrackLoad
    rts

GetNextRandomTrack:
    rep #$20
    lda #MAX_TRACKS
    cmp #$0001
    beq .EndRandom

    lda FrameCount
    and #$001F          
    inc a               
    clc
    adc CurrentTrack    

.WrapLoop:              
    cmp #MAX_TRACKS_LIMIT
    bcc .CheckSame      
    sec
    sbc #MAX_TRACKS     
    bra .WrapLoop
    
.CheckSame:             
    cmp #$0000
    bne .NotZero
    lda #$0001
.NotZero:
    cmp CurrentTrack
    bne .SaveRandom     
    inc a               
    cmp #MAX_TRACKS_LIMIT
    bcc .SaveRandom     
    sec                 
    sbc #MAX_TRACKS     
    
.SaveRandom:
    sta CurrentTrack    
.EndRandom:
    rts

StopPlay_Soft:
    lda #$0000
    sta PlayState
    sta SubMs           
    sta SubSecCounter   
    sta CurrentSec      
    sta CurrentMin      
    sta CurrentTotalSec 
    sta CurrentLyricIdx 
    
    lda #$0001
    sta UpdateStateUI   
    sta UpdateTimerUI   
    
    lda LyricEnabled
    bne .KeepLyricsSoft
    lda #$FFFF          
    sta UpdateLyricUI   
    bra .DoneSoft
.KeepLyricsSoft:
    lda #$0002             
    sta LyricDelayTimer
.DoneSoft:
    
    sep #$20
    lda #$00
    sta $2007           
    rep #$20
    rts
    
TriggerTrackLoad:
    rep #$20
    lda #COLOR_RED
    sta IndicatorColor  
    
    lda PlayState
    cmp #$0002          
    bne .KeepState
    lda #$0000
    sta PlayState
.KeepState:
    lda #$0001
    sta UpdateStateUI   

    lda #$0000
    sta SubMs           
    sta SubSecCounter   
    sta CurrentSec
    sta CurrentMin
    sta CurrentTotalSec 
    sta CurrentLyricIdx 
    
    lda #$0001
    sta UpdateTrackUI
    sta UpdateTimerUI
    
    lda CurrentTrack
    dec a
    sta ScratchMath
    asl a
    clc
    adc ScratchMath
    tax
    lda.l Lyric_Meta_Ptrs, x
    sta LyricMetaPtr
    sep #$20
    lda.l Lyric_Meta_Ptrs+2, x
    sta LyricMetaPtr+2
    rep #$20
    
    lda LyricEnabled
    bne .KeepLyricsOn
    lda #$FFFF          
    sta UpdateLyricUI   
    bra .DoneLyricTrigger
.KeepLyricsOn:
    lda #$0002             
    sta LyricDelayTimer
.DoneLyricTrigger:

    sep #$20            
    lda #$00
    sta $2007    
    rep #$20            
    lda CurrentTrack
    sta $2004           
    sep #$20
    lda #$01
    sta MsuState        
    rep #$20            
    rts

InitSPC:
    rep #$20            
    sep #$10            
    lda #$BBAA          
.WaitBoot:
    cmp $2140
    bne .WaitBoot
    lda #$0200          
    sta $2142
    ldx #$01            
    stx $2141
    ldx #$CC            
    stx $2140
.WaitEcho:
    cpx $2140
    bne .WaitEcho
    sep #$20            
    ldx #$00
    ldy #20
.TransferLoop:
    lda SpcPayload, x
    sta $2141           
    stx $2140           
.WaitCounter:
    cpx $2140
    bne .WaitCounter    
    inx
    dey
    bne .TransferLoop
    rep #$20            
    lda #$0200          
    sta $2142
    sep #$20            
    stz $2141           
    ldx $2140
    inx
    inx
    stx $2140           
.WaitExecute:
    cpx $2140
    bne .WaitExecute
    sep #$20            
    rep #$10            
    rts

DetectSystemRegion:
    sep #$20
    rep #$10
    ; 1. 用 PPU V-IRQ (第 270 行) 测 50Hz / 60Hz
    lda #$0E
    sta $4209
    lda #$01
    sta $420A
    lda #$21
    sta $4200

.WaitVB1:
    lda $4212
    bpl .WaitVB1
.WaitVBEnd1:
    lda $4212
    bmi .WaitVBEnd1
    lda $4211

.WaitVB2:
    lda $4212
    bpl .WaitVB2
.WaitVBEnd2:
    lda $4212
    bmi .WaitVBEnd2
    lda $4211
    rol a
    lda #$00
    rol a
    rep #$20
    and #$0001
    sta Is50Hz

    ; 2. 差分测速：分别测 998 号轨 (0.25s) 和 999 号轨 (0.75s)
    stz CalibShort
    stz CalibLong
    stz CalibDelta
    stz CalibStatus
    stz PlatformType    ; 默认 0 = EMU (缺校准轨时安全回退)

    lda #$03E6          ; Track 998 (0.25s)
    jsr MeasureMsuTrack
    bcc .ShortOK
    rep #$20
    lda #$0001          ; 01 = 998号轨失败
    sta CalibStatus
    bra .CalibDone
.ShortOK:
    stx CalibShort

    rep #$20
    lda #$03E7          ; Track 999 (0.75s)
    jsr MeasureMsuTrack
    bcc .LongOK
    rep #$20
    lda #$0002          ; 02 = 999号轨失败
    sta CalibStatus
    bra .CalibDone
.LongOK:
    stx CalibLong

    ; 3. 计算净差值 Delta = CalibLong - CalibShort
    rep #$20
    lda CalibLong
    sec
    sbc CalibShort
    bcs .DiffOK
    lda #$0003          ; 03 = Long < Short 异常
    sta CalibStatus
    bra .CalibDone
.DiffOK:
    sta CalibDelta

    ; 优先判定 MiSTer (3000 <= CalibShort < 3750，即 $0BB8 ~ $0EA5)
    lda CalibShort
    cmp #$0BB8
    bcc .CheckRealHW
    cmp #$0EA6
    bcs .CheckRealHW
    lda #$0002
    sta PlatformType
    bra .CalibDone

.CheckRealHW:
    ; 判定是否为真机烧录卡 (7850 <= Delta <= 7865，即 $1EAA ~ $1EB9)
    lda CalibDelta
    cmp #$1EAA
    bcc .CheckRange
    cmp #$1EBA
    bcs .CheckRange
    lda #$0001
    sta PlatformType
    bra .CalibDone

.CheckRange:
    ; 区间标记 ($1C00~$2200)
    cmp #$1C00
    bcc .OutOfRange
    cmp #$2200
    bcc .CalibDone
.OutOfRange:
    lda #$0004          ; 04 = 超出常规区间 (仍保留实测值显示)
    sta CalibStatus

.CalibDone:
    sep #$20
    lda #$00
    sta $2007
    rts

; ==============================================================================
; 公共 MSU-1 单轨 H-Blank 扫描线测量子程序
; 输入: 16-bit A = 目标曲目号 ($03E6 或 $03E7)
; 输出: Carry = 0 成功 (X = 16-bit 扫描线计数); Carry = 1 失败/缺轨/超时
; ==============================================================================
MeasureMsuTrack:
    rep #$30
    pha
    sep #$20
    lda #$00
    sta $2007
    sta $2006
    rep #$20
    pla
    sta $2004
    sep #$20

    ldy #$0004
.WaitSeekOuter:
    ldx #$FFFF
.WaitSeek:
    lda $2000
    bit #$40
    beq .SeekDone
    dex
    bne .WaitSeek
    dey
    bne .WaitSeekOuter
    bra .Fail

.SeekDone:
    lda $2000
    bit #$08
    bne .Fail

    lda #$01
    sta $2007

    ldx #$FFFF
.WaitPlayStart:
    lda $2000
    bit #$10
    bne .PlayStarted
    dex
    bne .WaitPlayStart
    bra .Fail

.PlayStarted:
.SyncH1:
    lda $4212
    bit #$40
    bne .SyncH1
.SyncH2:
    lda $4212
    bit #$40
    beq .SyncH2

    ldx #$0000

.MeasureLoop:
.WaitHLow:
    lda $2000
    bit #$10
    beq .MeasureDone
    lda $4212
    bit #$40
    bne .WaitHLow

.WaitHHigh:
    lda $2000
    bit #$10
    beq .MeasureDone
    lda $4212
    bit #$40
    beq .WaitHHigh

    inx
    cpx #$6000
    bcc .MeasureLoop

.Fail:
    lda #$00
    sta $2007
    sec
    rts

.MeasureDone:
    lda #$00
    sta $2007
    clc
    rts

; ==============================================================================
; ★ 最后一行居中检测信息显示 / 清除 (Row 25~26, Col 9~21)
; 格式: [Status(2位)] [Short(6位)] [Long(6位)] [Delta(6位)]
; ==============================================================================
DrawCalibDebug:
    sep #$20
    lda #$80
    sta $2115
    rep #$30

    lda CalibStatus
    ldy #$0329          ; Row 25, Col 9
    jsr DrawTwoDigits

    lda CalibShort
    ldy #$032B          ; Row 25, Col 11..13
    jsr DrawDec6

    lda CalibLong
    ldy #$032F          ; Row 25, Col 15..17
    jsr DrawDec6

    lda CalibDelta
    ldy #$0333          ; Row 25, Col 19..21
    jsr DrawDec6
    rts

ClearCalibDebug:
    sep #$20
    lda #$80
    sta $2115
    rep #$30

    lda #$0329          ; Row 25, Col 9..21
    sta $2116
    ldx #$000D
.ClrTop:
    stz $2118
    dex
    bne .ClrTop

    lda #$0349          ; Row 26, Col 9..21
    sta $2116
    ldx #$000D
.ClrBot:
    stz $2118
    dex
    bne .ClrBot
    rts

DrawDec6:
    rep #$30
    sta $4204
    sep #$20
    lda #$64
    sta $4206
    nop : nop : nop : nop : nop : nop : nop : nop
    rep #$20
    lda $4216
    pha
    lda $4214
    sta $4204
    sep #$20
    lda #$64
    sta $4206
    nop : nop : nop : nop : nop : nop : nop : nop
    rep #$20
    lda $4216
    pha
    lda $4214
    jsr DrawTwoDigits
    iny
    pla
    jsr DrawTwoDigits
    iny
    pla
    jsr DrawTwoDigits
    rts

DrawTwoDigits:
    rep #$30
    asl a
    tax
    tya
    sta $2116
    lda.l NumberMaps_Top, x
    sta $2118
    tya
    clc
    adc #$0020
    sta $2116
    lda.l NumberMaps_Bot, x
    sta $2118
    rts

SpcPayload:
    db $8F, $0C, $F2, $8F, $7F, $F3 
    db $8F, $1C, $F2, $8F, $7F, $F3 
    db $8F, $6C, $F2, $8F, $00, $F3 
    db $2F, $FE                     

incsrc "lrc.asm"    
incsrc "audio_meta.asm"
incsrc "ui_data.asm"