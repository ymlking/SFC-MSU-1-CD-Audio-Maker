#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# 编译命令: pyinstaller --noconsole --onefile --name "SFC MSU-1 次世代数字专辑压制台" "SFC MSU-1 次世代数字专辑压制台.py"


import os
import sys
import struct
import subprocess
import tkinter as tk
from tkinter import ttk, filedialog, messagebox, scrolledtext
import threading
import re
import shutil
from PIL import Image, ImageDraw, ImageFont

if getattr(sys, 'frozen', False):
    BASE_DIR = os.path.dirname(sys.executable)
else:
    BASE_DIR = os.path.dirname(os.path.abspath(__file__))

PROJECT_NAME = "msu_player"
OUTPUT_DIR = os.path.join(BASE_DIR, "SFC_Album")
SRC_DIR = os.path.join(BASE_DIR, "src")

for d in [OUTPUT_DIR, SRC_DIR]:
    if not os.path.exists(d): 
        os.makedirs(d)

# 动态绑定 src 目录下的编译工具与资源文件 (彻底移除 ffprobe)
FFMPEG_EXE = os.path.join(SRC_DIR, "ffmpeg.exe") if sys.platform == 'win32' else os.path.join(SRC_DIR, "ffmpeg")
if not os.path.exists(FFMPEG_EXE): FFMPEG_EXE = "ffmpeg"

ASAR_EXE = os.path.join(SRC_DIR, "asar.exe") if sys.platform == 'win32' else os.path.join(SRC_DIR, "asar")
if not os.path.exists(ASAR_EXE): ASAR_EXE = "asar"

MAIN_ASM = os.path.join(SRC_DIR, "main.asm")
AUDIO_META_ASM = os.path.join(SRC_DIR, "audio_meta.asm")
UI_DATA_ASM = os.path.join(SRC_DIR, "ui_data.asm")

CREATE_NO_WINDOW = 0x08000000 if sys.platform == 'win32' else 0

def get_text_width(text):
    return sum(16 if ord(c) > 127 else 8 for c in text)

def parse_lrc(filepath, manual_offset_ms=0):
    raw_lyrics = []
    if os.path.exists(filepath):
        content = ""
        try:
            with open(filepath, 'r', encoding='utf-8-sig') as f:
                content = f.read()
        except UnicodeDecodeError:
            with open(filepath, 'r', encoding='gb18030', errors='ignore') as f:
                content = f.read()
                
        # 解析 LRC 全局 offset
        global_offset_ms = 0
        offset_match = re.search(r'\[offset:([+-]?\d+)\]', content)
        if offset_match:
            global_offset_ms = int(offset_match.group(1))
            
        for line in content.splitlines():
            tags = re.findall(r'\[(\d+):(\d+\.\d+)\]', line)
            if tags:
                text = re.sub(r'\[.*?\]', '', line).strip()
                if not text: continue 
                for m, s in tags:
                    total_msecs = int(m) * 60000 + int(float(s) * 1000)
                    total_msecs += global_offset_ms + manual_offset_ms
                    total_msecs = max(0, total_msecs)  # 防爆音结界
                    
                    # 🚀 先把绝对毫秒存起来，用于后续排队运算
                    raw_lyrics.append({"time": total_msecs, "text": text})
                    
    if not raw_lyrics:
        return [(0, 0, "暂 无 歌 词")]

    # 先按绝对时间排序
    raw_lyrics.sort(key=lambda x: x["time"])

    # 🚀 [逻辑 1] 如果开头不是 00:00.00，强行插入空行
    if raw_lyrics[0]["time"] > 0:
        raw_lyrics.insert(0, {"time": 0, "text": " "})
    else:
        raw_lyrics[0]["time"] = 0

    # 🚀 [逻辑 2] 彻底解决相同时间戳的“踩踏”问题
    lyrics = []
    last_msecs = -1
    # 50毫秒错峰延迟 (约 SFC NTSC 的 3 帧，给 DMA 充足的喘息时间)
    SAFE_DELAY_MS = 50 

    for item in raw_lyrics:
        current_msecs = item["time"]
        
        # 撞车检测：如果当前时间 <= 上一个排队完成的时间
        if current_msecs <= last_msecs:
            current_msecs = last_msecs + SAFE_DELAY_MS
            
        last_msecs = current_msecs
        
        # 重新换算为这套次世代汇编引擎需要的 sec 和 ms 格式
        sec = current_msecs // 1000
        ms = current_msecs % 1000
        lyrics.append((sec, ms, item["text"]))

    return lyrics

def extract_8x8_to_snes_2bpp(img, start_x, start_y):
    pixels = img.load()
    block = bytearray(16)
    for y in range(8):
        plane0 = 0
        for x in range(8):
            if pixels[start_x + x, start_y + y]:
                plane0 |= (1 << (7 - x))
        block[y*2] = plane0
        block[y*2+1] = 0 
    return block

class SFC_MSU_Builder(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("SFC MSU-1 次世代数字专辑压制台")
        self.minsize(850, 620)
        self.config(bg="#F5F5F7") 
        self.style = ttk.Style()
        self.style.configure(".", font=("宋体", 10))
        self.style.configure("Title.TLabel", font=("Microsoft YaHei", 14, "bold"), foreground="#2c3e50")
        self.tracks = []
        self.MAX_TRACKS = 99
        self.create_widgets()

    def validate_pixel_width(self, text):
        # 像素级动态宽度验证：224 像素 (等效14个汉字或28个英文)
        return get_text_width(text) <= 224

    def truncate_to_224_pixels(self, text):
        while get_text_width(text) > 224 and len(text) > 0:
            text = text[:-1]
        return text

    def set_ui_state(self, state):
        self.btn_add.config(state=state)
        self.btn_remove.config(state=state)
        self.btn_up.config(state=state)
        self.btn_down.config(state=state)
        self.btn_clear.config(state=state)
        self.btn_save_edit.config(state=state)
        self.btn_update_lrc.config(state=state)
        self.offset_spinbox.config(state=state)
        self.chk_clean.config(state=state)
        if state == "normal":
            self.compile_btn.config(state="normal", text="💿 压 制 SFC 虚 拟 专 辑 卡 带")
        else:
            self.compile_btn.config(state="disabled", text="⚙ 压 制 中 ...")

    def create_widgets(self):
        main_frame = ttk.Frame(self)
        main_frame.pack(fill=tk.BOTH, expand=True, padx=20, pady=15)
        
        title_label = ttk.Label(main_frame, text="SFC MSU-1 动态元数据压制台", style="Title.TLabel")
        title_label.pack(pady=(0, 10))
        
        list_outer_frame = ttk.LabelFrame(main_frame, text=f"播放列表 (最多 {self.MAX_TRACKS} 首)", padding="10")
        list_outer_frame.pack(fill=tk.BOTH, expand=True, pady=(0, 10))
        
        left_list_frame = ttk.Frame(list_outer_frame)
        left_list_frame.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)
        
        scrollbar = ttk.Scrollbar(left_list_frame, orient=tk.VERTICAL)
        self.track_listbox = tk.Listbox(left_list_frame, height=12, font=("Consolas", 10), selectmode=tk.EXTENDED, exportselection=False, yscrollcommand=scrollbar.set)
        scrollbar.config(command=self.track_listbox.yview)
        scrollbar.pack(side=tk.RIGHT, fill=tk.Y)
        self.track_listbox.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)
        self.track_listbox.bind('<<ListboxSelect>>', self.on_track_select)
        
        btn_frame = ttk.Frame(list_outer_frame)
        btn_frame.pack(side=tk.LEFT, fill=tk.Y, padx=(10, 10))
        
        self.btn_add = ttk.Button(btn_frame, text="添加音频...", command=self.add_track)
        self.btn_add.pack(fill=tk.X, pady=2)
        self.btn_remove = ttk.Button(btn_frame, text="移除选中", command=self.remove_track)
        self.btn_remove.pack(fill=tk.X, pady=2)
        self.btn_up = ttk.Button(btn_frame, text="上移", command=lambda: self.move_track(-1))
        self.btn_up.pack(fill=tk.X, pady=2)
        self.btn_down = ttk.Button(btn_frame, text="下移", command=lambda: self.move_track(1))
        self.btn_down.pack(fill=tk.X, pady=2)
        self.btn_clear = ttk.Button(btn_frame, text="清空列表", command=self.clear_tracks)
        self.btn_clear.pack(fill=tk.X, pady=2)

        edit_frame = ttk.LabelFrame(list_outer_frame, text="元数据信息编辑", padding="10")
        edit_frame.pack(side=tk.RIGHT, fill=tk.BOTH, expand=False, ipadx=10)
        
        vcmd = (self.register(self.validate_pixel_width), '%P')
        
        self.edit_orig_name_var = tk.StringVar(value="[未选择曲目]")
        ttk.Label(edit_frame, text="原始文件名:").pack(anchor=tk.W)
        ttk.Entry(edit_frame, textvariable=self.edit_orig_name_var, state="readonly", width=28).pack(fill=tk.X, pady=(0, 5))
        
        ttk.Label(edit_frame, text="艺术家 (最长 224px 动态排版):").pack(anchor=tk.W)
        self.edit_custom_artist_var = tk.StringVar()
        ttk.Entry(edit_frame, textvariable=self.edit_custom_artist_var, validate="key", validatecommand=vcmd, width=28).pack(fill=tk.X, pady=2)
        
        ttk.Label(edit_frame, text="歌曲名 (最长 224px 动态排版):").pack(anchor=tk.W, pady=(5,0))
        self.edit_custom_name_var = tk.StringVar()
        ttk.Entry(edit_frame, textvariable=self.edit_custom_name_var, validate="key", validatecommand=vcmd, width=28).pack(fill=tk.X, pady=2)

        ttk.Label(edit_frame, text="歌词微调 (毫秒, ±2000):").pack(anchor=tk.W, pady=(5,0))
        self.edit_lrc_offset_var = tk.IntVar(value=0)
        self.offset_spinbox = ttk.Spinbox(edit_frame, from_=-2000, to=2000, increment=50, textvariable=self.edit_lrc_offset_var, width=26)
        self.offset_spinbox.pack(fill=tk.X, pady=2)

        btn_action_frame = ttk.Frame(edit_frame)
        btn_action_frame.pack(fill=tk.X, pady=(10, 0))
        
        self.btn_save_edit = ttk.Button(btn_action_frame, text="保存内存修改", command=self.save_track_edit)
        self.btn_save_edit.pack(side=tk.LEFT, fill=tk.X, expand=True, padx=(0, 2))
        
        self.btn_update_lrc = ttk.Button(btn_action_frame, text="更新LRC文件", command=self.update_lrc_file)
        self.btn_update_lrc.pack(side=tk.RIGHT, fill=tk.X, expand=True, padx=(2, 0))

        action_frame = ttk.Frame(main_frame)
        action_frame.pack(fill=tk.X, pady=(0, 5))

        self.clean_temp_var = tk.BooleanVar(value=True)
        self.chk_clean = tk.Checkbutton(action_frame, text="压制前清空输出目录，压制后清理 src 编译垃圾", variable=self.clean_temp_var, bg="#F5F5F7")
        self.chk_clean.pack(anchor=tk.W, pady=(0, 5))

        self.compile_btn = tk.Button(action_frame, text="💿 压 制 SFC 虚 拟 专 辑 卡 带", bg="#0078D7", fg="white", 
                                   font=("Microsoft YaHei", 12, "bold"), bd=0, cursor="hand2", command=self.start_build_thread)
        self.compile_btn.pack(fill=tk.X, ipady=8)
        
        log_frame = ttk.LabelFrame(main_frame, text="编译与运行日志", padding="5")
        log_frame.pack(fill=tk.BOTH, expand=True, pady=(5,0))
        self.log_box = scrolledtext.ScrolledText(log_frame, wrap=tk.WORD, font=("Consolas", 9), height=7, bg="#1E1E1E", fg="#00FF00", bd=0)
        self.log_box.pack(fill=tk.BOTH, expand=True)

    def log(self, text):
        def _update_ui():
            self.log_box.insert(tk.END, text + "\n")
            self.log_box.see(tk.END)
            self.update_idletasks()
        self.after(0, _update_ui)

    def get_audio_duration(self, file_path):
        # ★ 纯靠 FFmpeg 解析时长，告别 FFprobe
        try:
            cmd = [FFMPEG_EXE, '-i', file_path]
            process = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, creationflags=CREATE_NO_WINDOW)
            _, stderr = process.communicate(timeout=5)
            output = stderr.decode('utf-8', errors='ignore')
            match = re.search(r'Duration:\s*(\d+):(\d+):(\d+\.\d+)', output)
            if match:
                h, m, s = match.groups()
                return int(h) * 3600 + int(m) * 60 + float(s)
        except Exception:
            pass
        return 0.0

    def refresh_listbox(self):
        self.track_listbox.delete(0, tk.END)
        for i, t in enumerate(self.tracks):
            artist = t['custom_artist']
            name = t['custom_name']
            dur_sec = int(t.get('duration', 0))
            mm, ss = dur_sec // 60, dur_sec % 60
            offset = t.get('lrc_offset', 0)
            
            if t['has_lrc']:
                lrc_mark = f"[LRC {offset:+}ms]" if offset != 0 else "[LRC      ]"
            else:
                lrc_mark = "[---------]"
                
            self.track_listbox.insert(tk.END, f"{i+1:02d}. {lrc_mark} [{mm:02d}:{ss:02d}] {artist} - {name}")

    def on_track_select(self, event):
        sel = self.track_listbox.curselection()
        if len(sel) == 1:
            idx = sel[0]
            t = self.tracks[idx]
            self.edit_orig_name_var.set(t['original_name'])
            self.edit_custom_artist_var.set(t['custom_artist'])
            self.edit_custom_name_var.set(t['custom_name'])
            self.edit_lrc_offset_var.set(t.get('lrc_offset', 0))

    def save_track_edit(self):
        sel = self.track_listbox.curselection()
        if len(sel) == 1:
            idx = sel[0]
            self.tracks[idx]['custom_name'] = self.edit_custom_name_var.get().strip()
            self.tracks[idx]['custom_artist'] = self.edit_custom_artist_var.get().strip()
            
            try:
                offset_val = int(self.edit_lrc_offset_var.get())
                offset_val = max(-2000, min(2000, offset_val))
                self.edit_lrc_offset_var.set(offset_val)
                self.tracks[idx]['lrc_offset'] = offset_val
            except ValueError:
                self.edit_lrc_offset_var.set(0)
                self.tracks[idx]['lrc_offset'] = 0
                
            self.refresh_listbox()
            self.track_listbox.selection_set(idx)

    def update_lrc_file(self):
        sel = self.track_listbox.curselection()
        if len(sel) != 1:
            messagebox.showinfo("提示", "请先在列表中选中一首曲目。")
            return
            
        idx = sel[0]
        t = self.tracks[idx]
        
        if not t['has_lrc']:
            messagebox.showwarning("警告", "该曲目没有关联的 LRC 歌词文件！")
            return
            
        self.save_track_edit()
        
        offset_ms = t.get('lrc_offset', 0)
        if offset_ms == 0:
            messagebox.showinfo("提示", "微调值为 0，无需物理修改文件。")
            return
            
        lrc_path = t['lrc_path']
        bak_path = lrc_path + ".bak"
        
        # ★ 只在第一次微调时生成唯一备份
        if not os.path.exists(bak_path):
            try:
                shutil.copy2(lrc_path, bak_path)
                self.log(f"[*] 已创建初始歌词备份: {os.path.basename(bak_path)}")
            except Exception as e:
                messagebox.showerror("错误", f"备份源文件失败，取消修改。\n{e}")
                return
        else:
            self.log(f"[*] 发现已有初始备份 {os.path.basename(bak_path)}，跳过备份直接更新。")
            
        try:
            with open(lrc_path, 'r', encoding='utf-8-sig') as f:
                content = f.read()
        except UnicodeDecodeError:
            with open(lrc_path, 'r', encoding='gb18030', errors='ignore') as f:
                content = f.read()

        def replace_time_tag(match):
            mins = int(match.group(1))
            secs = int(match.group(2))
            msecs_str = match.group(3)
            msecs = int(msecs_str.ljust(3, '0')[:3]) if msecs_str else 0
            
            total_ms = mins * 60000 + secs * 1000 + msecs + offset_ms
            total_ms = max(0, total_ms)
            
            new_mins = total_ms // 60000
            new_secs = (total_ms % 60000) // 1000
            new_msecs = (total_ms % 1000) // 10 
            return f"[{new_mins:02d}:{new_secs:02d}.{new_msecs:02d}]"

        new_content = re.sub(r'\[(\d{2}):(\d{2})(?:\.(\d+))?\]', replace_time_tag, content)
        
        try:
            with open(lrc_path, 'w', encoding='utf-8') as f:
                f.write(new_content)
        except Exception as e:
            messagebox.showerror("错误", f"回写歌词文件失败:\n{e}")
            return
            
        t['lrc_offset'] = 0
        self.edit_lrc_offset_var.set(0)
        self.refresh_listbox()
        self.track_listbox.selection_set(idx)
        
        self.log(f"[✔] {os.path.basename(lrc_path)} 修正完毕 (已平移 {offset_ms:+}ms，参数已归零)。")

    def add_track(self):
        if len(self.tracks) >= self.MAX_TRACKS: return
        files = filedialog.askopenfilenames(title="选择音频文件", filetypes=[("音频", "*.mp3 *.wav *.flac *.ogg *.pcm")])
        for f in files:
            if len(self.tracks) < self.MAX_TRACKS:
                norm_f = os.path.normpath(f)
                orig_name = os.path.splitext(os.path.basename(norm_f))[0]
                dur = self.get_audio_duration(norm_f)
                
                if ' - ' in orig_name:
                    parts = orig_name.split(' - ', 1)
                    artist, name = parts[0].strip(), parts[1].strip()
                elif '-' in orig_name:
                    parts = orig_name.split('-', 1)
                    artist, name = parts[0].strip(), parts[1].strip()
                else:
                    artist, name = "未知艺术家", orig_name.strip()
                    
                artist = self.truncate_to_224_pixels(artist)
                name = self.truncate_to_224_pixels(name)
                
                base_path = os.path.splitext(norm_f)[0]
                lrc_path = ""
                has_lrc = False
                for ext in [".lrc", ".LRC", ".Lrc"]:
                    test_path = base_path + ext
                    if os.path.exists(test_path):
                        lrc_path = test_path
                        has_lrc = True
                        break

                self.tracks.append({
                    'path': norm_f, 
                    'original_name': orig_name, 
                    'custom_name': name, 
                    'custom_artist': artist,
                    'duration': dur,
                    'lrc_path': lrc_path,
                    'has_lrc': has_lrc,
                    'lrc_offset': 0
                })
        self.refresh_listbox()

    def remove_track(self):
        sel = self.track_listbox.curselection()
        if sel:
            for idx in sorted(sel, reverse=True): self.tracks.pop(idx)
            self.refresh_listbox()

    def move_track(self, direction):
        sel = self.track_listbox.curselection()
        if not sel: return
        indices = list(sel)
        new_sel = []
        if direction == -1:
            indices.sort()
            for idx in indices:
                if idx > 0 and (idx - 1) not in indices:
                    self.tracks[idx], self.tracks[idx - 1] = self.tracks[idx - 1], self.tracks[idx]
                    new_sel.append(idx - 1)
                else: new_sel.append(idx)
        elif direction == 1:
            indices.sort(reverse=True)
            for idx in indices:
                if idx < len(self.tracks) - 1 and (idx + 1) not in indices:
                    self.tracks[idx], self.tracks[idx + 1] = self.tracks[idx + 1], self.tracks[idx]
                    new_sel.append(idx + 1)
                else: new_sel.append(idx)
                
        self.refresh_listbox()
        
        for idx in new_sel: 
            self.track_listbox.selection_set(idx)
            self.track_listbox.see(idx)

    def clear_tracks(self):
        self.tracks.clear()
        self.refresh_listbox()

    def start_build_thread(self):
        if not self.tracks: 
            messagebox.showwarning("提示", "请先添加曲目！")
            return
            
        # 编译前预检：检查所有歌词是否超出 SFC VRAM 的 384 像素物理极限
        has_overlong = False
        overlong_warning_msg = ""
        for t in self.tracks:
            if t['has_lrc']:
                parsed_lrc = parse_lrc(t['lrc_path'], t.get('lrc_offset', 0))
                for _, _, txt in parsed_lrc:
                    if get_text_width(txt) > 384:
                        has_overlong = True
                        if not overlong_warning_msg:
                            overlong_warning_msg = f"曲目: {t['custom_name']}\n超长歌词: {txt}"
                        break
                        
        if has_overlong:
            if not messagebox.askokcancel(
                "发现超长歌词", 
                f"发现超过 384 像素宽度的歌词，将被自动安全截断。\n(SFC 高分屏单行物理极限为 24 个汉字)\n\n示例：\n{overlong_warning_msg}\n\n是否确认截断并继续压制？\n(点击取消将停止编译，您可以修改LRC后重试)"
            ):
                return

        self.set_ui_state("disabled")
        self.log_box.delete(1.0, tk.END)
        threading.Thread(target=self.build_process, daemon=True).start()

    def build_process(self):
        try:
            self.log("[*] [1/4] 清理输出目录并生成校准轨...")
            if self.clean_temp_var.get():
                for f in os.listdir(OUTPUT_DIR):
                    file_path = os.path.join(OUTPUT_DIR, f)
                    if os.path.isfile(file_path):
                        try: os.remove(file_path)
                        except Exception: pass
            
            with open(os.path.join(OUTPUT_DIR, f"{PROJECT_NAME}.msu"), "w") as f: pass
            # ★ 生成 998 号轨 (0.25s) 与 999 号轨 (0.75s) 静音校准轨
            calib_short = os.path.join(OUTPUT_DIR, f"{PROJECT_NAME}-998.pcm")
            with open(calib_short, "wb") as f:
                f.write(b"MSU1" + struct.pack("<I", 0) + bytes(11025 * 4))
            calib_long = os.path.join(OUTPUT_DIR, f"{PROJECT_NAME}-999.pcm")
            with open(calib_long, "wb") as f:
                f.write(b"MSU1" + struct.pack("<I", 0) + bytes(33075 * 4))
                
            self.log("[*] [2/4] 转换与部署 MSU-1 音频...")
            durations = [(0, 0)] 
            total_tracks = len(self.tracks)
            for i, t in enumerate(self.tracks):
                src_file = t['path']
                pcm_path = os.path.join(OUTPUT_DIR, f"{PROJECT_NAME}-{i+1}.pcm")
                if src_file.lower().endswith(".pcm"):
                    self.log(f"  -> 直传: {os.path.basename(src_file)}")
                    shutil.copy2(src_file, pcm_path)
                    pcm_size = os.path.getsize(pcm_path) - 8
                    total_secs = max(0, pcm_size) // 176400
                    durations.append((total_secs // 60, total_secs % 60))
                else:
                    self.log(f"  -> 转换并截取精确长度: {os.path.basename(src_file)}")
                    raw_temp = os.path.join(OUTPUT_DIR, "temp.raw")
                    cmd = [FFMPEG_EXE, "-y", "-i", src_file]
                    
                    if t['duration'] > 0:
                        cmd.extend(["-t", str(t['duration'])]) 
                        
                    cmd.extend(["-f", "s16le", "-ar", "44100", "-ac", "2", raw_temp])
                    subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=CREATE_NO_WINDOW)
                    
                    with open(pcm_path, "wb") as out_f, open(raw_temp, "rb") as raw_f:
                        out_f.write(b"MSU1" + struct.pack("<I", 0) + raw_f.read())         
                    if os.path.exists(raw_temp): os.remove(raw_temp)
                    
                    pcm_size = os.path.getsize(pcm_path) - 8
                    total_secs = max(0, pcm_size) // 176400
                    durations.append((total_secs // 60, total_secs % 60))

            self.log("[*] [3/4] 正在生成动静分离的 Tilemap 骨架与字模...")
            with open(AUDIO_META_ASM, "w") as f:
                f.write(f"MAX_TRACKS = ${total_tracks:04X}\nMAX_TRACKS_LIMIT = ${total_tracks + 1:04X}\n\n")
                f.write("TrackTotalMin:\n    db " + ", ".join([f"${m:02X}" for m, s in durations]) + "\n")
                f.write("TrackTotalSec:\n    db " + ", ".join([f"${s:02X}" for m, s in durations]) + "\n")
            self.generate_ui_data(total_tracks)

            self.log("[*] [4/4] 正在调用 Asar 编译 ROM...")
            rom_dest = os.path.join(OUTPUT_DIR, f"{PROJECT_NAME}.sfc")
            
            asar_cmd = ASAR_EXE if os.path.exists(ASAR_EXE) else "asar"
            
            result = subprocess.run([asar_cmd, MAIN_ASM, rom_dest], capture_output=True, text=True, creationflags=CREATE_NO_WINDOW)
            if result.returncode == 0: 
                rom_size = os.path.getsize(rom_dest)
                pow2 = 131072
                while pow2 < rom_size: pow2 *= 2
                if rom_size < pow2:
                    with open(rom_dest, "ab") as f:
                        f.write(b'\xFF' * (pow2 - rom_size))
                
                # ★ 编译成功后清理垃圾
                if self.clean_temp_var.get():
                    self.log("[*] 正在清理 src 目录编译临时文件...")
                    for asm_file in [AUDIO_META_ASM, UI_DATA_ASM]:
                        if os.path.exists(asm_file):
                            try: os.remove(asm_file)
                            except Exception: pass
                            
                self.log(f"\n[✔] 编译大成功！请使用模拟器打开 {OUTPUT_DIR} 目录下的 {PROJECT_NAME}.sfc")
            else: 
                self.log("❌ Asar 编译报错：\n" + (result.stderr or result.stdout))
                
        except Exception as e: 
            self.log(f"[✘] 致命错误: {e}")
        finally: 
            self.after(0, lambda: self.set_ui_state("normal"))

    def generate_ui_data(self, total_tracks):
        img = Image.new('1', (512, 256), color=0)
        draw = ImageDraw.Draw(img)
        
        fonts_to_try = ['font.otf', 'font.ttc', 'font.ttf', 'simhei.ttf', 'msyh.ttc', 'simsun.ttc', 'arial.ttf']
        font_main = None
        for f in fonts_to_try:
            try:
                src_font = os.path.join(SRC_DIR, f)
                if os.path.exists(src_font): font_main = ImageFont.truetype(src_font, 16); break
                else: font_main = ImageFont.truetype(f, 16); break
            except IOError: continue
        if font_main is None: font_main = ImageFont.load_default()

        top_title = "SFC MSU-1 动态歌词音频播放器"
        draw.text((max(0, (512 - get_text_width(top_title)) // 2) // 16 * 16, 16), top_title, font=font_main, fill=1)   
        draw.line((32, 40, 480, 40), fill=1, width=1)           
        
        draw.text((32, 48), "艺术家 ：", font=font_main, fill=1)         
        draw.text((32, 80), "当前曲目：", font=font_main, fill=1)
        
        draw.text((32, 112), "播放时长：", font=font_main, fill=1)
        draw.text((112, 112), "00", font=font_main, fill=1)
        slash_w, colon_w = get_text_width("/"), get_text_width(":")
        draw.text((128 + (16-colon_w)//2, 112), ":", font=font_main, fill=1)
        draw.text((144, 112), "00", font=font_main, fill=1)
        draw.text((160 + (16-slash_w)//2, 112), "/", font=font_main, fill=1)
        draw.text((176, 112), "00", font=font_main, fill=1)
        draw.text((192 + (16-colon_w)//2, 112), ":", font=font_main, fill=1)
        draw.text((208, 112), "00", font=font_main, fill=1)
        draw.text((32, 144), "曲目编号：", font=font_main, fill=1)
        draw.text((112, 144), "01", font=font_main, fill=1)
        draw.text((128 + (16-slash_w)//2, 144), "/", font=font_main, fill=1)
        draw.text((144, 144), f"{total_tracks:02d}", font=font_main, fill=1)
        draw.text((288, 144), "播放状态：就绪", font=font_main, fill=1)
        
        bottom_text = "[+]切歌  [A]播放/暂停  [B]停止  [SEL]顺序播放  [START]歌词"
        draw.text((max(0, (512 - get_text_width(bottom_text)) // 2) // 8 * 8, 184), bottom_text, font=font_main, fill=1)

        modes = ["顺序播放", "循环播放", "单曲播放", "单曲循环", "随机播放"]
        for i, text in enumerate(modes): draw.text((i * 64, 224), text, font=font_main, fill=1)
        states = ["就绪", "播放", "暂停"]
        for i, text in enumerate(states): draw.text((i * 32, 240), text, font=font_main, fill=1)
        regions = ["EMU 60HZ", "EMU 50HZ", "REL 60HZ", "REL 50HZ", "MIS 60HZ", "MIS 50HZ"]
        for i, text in enumerate(regions): draw.text((128 + i * 64, 240), text, font=font_main, fill=1)

        tiles = bytearray()
        tiles.extend(bytearray(32)) 
        tile_dict = {tuple(bytearray(32)): 0}
        TILE_OFFSET = 0x0004 
        tile_idx = 2  
        tilemap = []

        def get_or_add_tile(blk):
            nonlocal tile_idx
            tup = tuple(blk)
            if tup not in tile_dict:
                tile_dict[tup] = tile_idx
                tiles.extend(blk)
                tile_idx += 2
            return tile_dict[tup] + TILE_OFFSET if tile_dict[tup] > 0 else 0

        for ty in range(32):      
            for tx in range(32):  
                img_block = Image.new('1', (16, 8), color=0)
                img_block.paste(img.crop((tx*16, ty*8, tx*16+16, ty*8+8)), (0, 0))
                left_blk = extract_8x8_to_snes_2bpp(img_block, 0, 0)
                right_blk = extract_8x8_to_snes_2bpp(img_block, 8, 0)
                base_val = get_or_add_tile(left_blk + right_blk)
                tilemap.append(base_val if ty < 28 else 0)

        ARTIST_DYN_TILE = 624
        TITLE_DYN_TILE = 680
        
        for i in range(14):
            tilemap[6*32 + 7 + i] = ARTIST_DYN_TILE + i*2
            tilemap[7*32 + 7 + i] = ARTIST_DYN_TILE + 28 + i*2
            tilemap[10*32 + 7 + i] = TITLE_DYN_TILE + i*2
            tilemap[11*32 + 7 + i] = TITLE_DYN_TILE + 28 + i*2

        LYRIC_TOP_TILE = 736
        LYRIC_MID_TILE = 832
        LYRIC_BOT_TILE = 928
        lyric_tilemap = [0] * (6 * 32)
        
        START_COL = 4
        for i in range(24):
            lyric_tilemap[0*32 + START_COL + i] = LYRIC_TOP_TILE + i*2
            lyric_tilemap[1*32 + START_COL + i] = LYRIC_TOP_TILE + 48 + i*2
            
            lyric_tilemap[2*32 + START_COL + i] = (LYRIC_MID_TILE + i*2) | 0x0C00
            lyric_tilemap[3*32 + START_COL + i] = (LYRIC_MID_TILE + 48 + i*2) | 0x0C00
            
            lyric_tilemap[4*32 + START_COL + i] = LYRIC_BOT_TILE + i*2
            lyric_tilemap[5*32 + START_COL + i] = LYRIC_BOT_TILE + 48 + i*2

        mode_maps = []
        for i in range(len(modes)):
            start_tx = (i * 64) // 16
            words = []
            for ty_offset in [224, 232]:
                for tx in range(start_tx, start_tx + 4):
                    blk = Image.new('1', (16, 8), color=0)
                    blk.paste(img.crop((tx*16, ty_offset, tx*16+16, ty_offset+8)), (0, 0))
                    words.append(get_or_add_tile(extract_8x8_to_snes_2bpp(blk, 0, 0) + extract_8x8_to_snes_2bpp(blk, 8, 0)))
            mode_maps.append(words)

        state_maps = []
        for i in range(len(states)):
            start_tx = (i * 32) // 16
            words = []
            for ty_offset in [240, 248]:
                for tx in range(start_tx, start_tx + 2):
                    blk = Image.new('1', (16, 8), color=0)
                    blk.paste(img.crop((tx*16, ty_offset, tx*16+16, ty_offset+8)), (0, 0))
                    tile_val = get_or_add_tile(extract_8x8_to_snes_2bpp(blk, 0, 0) + extract_8x8_to_snes_2bpp(blk, 8, 0))
                    words.append(tile_val)
            state_maps.append(words)

        region_maps = []
        for i in range(len(regions)):
            start_tx = (128 + i * 64) // 16
            words = []
            for ty_offset in [240, 248]:
                for tx in range(start_tx, start_tx + 4):
                    blk = Image.new('1', (16, 8), color=0)
                    blk.paste(img.crop((tx*16, ty_offset, tx*16+16, ty_offset+8)), (0, 0))
                    words.append(get_or_add_tile(extract_8x8_to_snes_2bpp(blk, 0, 0) + extract_8x8_to_snes_2bpp(blk, 8, 0)))
            region_maps.append(words)

        num_top, num_bot = [] , []
        for i in range(100):
            t_img = Image.new('1', (16, 16), color=0)
            ImageDraw.Draw(t_img).text((0, 0), f"{i:02d}", font=font_main, fill=1)
            num_top.append(get_or_add_tile(extract_8x8_to_snes_2bpp(t_img, 0, 0) + extract_8x8_to_snes_2bpp(t_img, 8, 0)))
            num_bot.append(get_or_add_tile(extract_8x8_to_snes_2bpp(t_img, 0, 8) + extract_8x8_to_snes_2bpp(t_img, 8, 8)))

        used_static_tiles = len(tiles) // 16
        max_static_tiles = ARTIST_DYN_TILE - TILE_OFFSET
        self.log(f"  -> 静态字模用量: {used_static_tiles} / {max_static_tiles} Tiles (剩余 {max_static_tiles - used_static_tiles})")
        if used_static_tiles > max_static_tiles:
            self.log(f"  [!] 警告：静态字模超出上限 {used_static_tiles - max_static_tiles} Tiles，请精简静态文字！")

        def get_canvas_gfx(img_canvas, width):
            gfx = bytearray()
            for ty in [0, 8]:
                for tx in range(0, width, 8):
                    gfx.extend(extract_8x8_to_snes_2bpp(img_canvas, tx, ty))
            return gfx

        def get_compact_lyric_gfx(img_canvas, center_x, text_w):
            gfx = bytearray()
            if text_w <= 0:
                gfx.extend(struct.pack("<H", 0))
                gfx.extend(struct.pack("<H", 0))
                return gfx

            start_col = center_x // 8
            end_col = (center_x + text_w + 7) // 8
            cols = end_col - start_col
            wram_offset = start_col * 16
            half_len = cols * 16

            gfx.extend(struct.pack("<H", wram_offset))
            gfx.extend(struct.pack("<H", half_len))

            for tx in range(start_col * 8, end_col * 8, 8):
                gfx.extend(extract_8x8_to_snes_2bpp(img_canvas, tx, 0))
            for tx in range(start_col * 8, end_col * 8, 8):
                gfx.extend(extract_8x8_to_snes_2bpp(img_canvas, tx, 8))
            return gfx

        artist_maps, title_maps, lyric_maps, lyric_times = [], [], [], []

        for t in self.tracks:
            canvas = Image.new('1', (224, 16), color=0)
            ImageDraw.Draw(canvas).text((0, 0), t['custom_artist'], font=font_main, fill=1)
            artist_maps.append(get_canvas_gfx(canvas, 224))
            
            canvas.paste(0, [0, 0, 224, 16])
            ImageDraw.Draw(canvas).text((0, 0), t['custom_name'], font=font_main, fill=1)
            title_maps.append(get_canvas_gfx(canvas, 224))

            lrc_canvas = Image.new('1', (384, 16), color=0)
            
            parsed_lrc = parse_lrc(t['lrc_path'], t.get('lrc_offset', 0))
            
            track_lmaps = []
            track_ltimes = []
            for sec, ms, text in parsed_lrc:
                lrc_canvas.paste(0, [0, 0, 384, 16])
                if text: 
                    text_w = get_text_width(text)
                    if text_w > 384:
                        while get_text_width(text + "…") > 384 and len(text) > 0:
                            text = text[:-1]
                        text += "…"
                        text_w = get_text_width(text)
                        
                    center_x = max(0, (384 - text_w) // 2)
                    ImageDraw.Draw(lrc_canvas).text((center_x, 0), text, font=font_main, fill=1)
                    track_lmaps.append(get_compact_lyric_gfx(lrc_canvas, center_x, text_w))
                else:
                    track_lmaps.append(get_compact_lyric_gfx(lrc_canvas, 0, 0))
                
                track_ltimes.append((sec, ms))
            
            lyric_maps.append(track_lmaps)
            lyric_times.append(track_ltimes)

        with open(UI_DATA_ASM, "w", encoding="utf-8") as f:
            f.write("org $018000\n")
            f.write("UIData_Tiles:\n")
            for i in range(0, len(tiles), 16): f.write("    db " + ", ".join([f"${b:02X}" for b in tiles[i:i+16]]) + "\n")
            f.write("UIData_Tiles_End:\n\nUIData_Map:\n")
            for i in range(0, 32*28, 8): f.write("    dw " + ", ".join([f"${w:04X}" for w in tilemap[i:i+8]]) + "\n")
            f.write("UIData_Map_End:\n\nLyric_Tilemap:\n")
            for i in range(0, len(lyric_tilemap), 8): f.write("    dw " + ", ".join([f"${w:04X}" for w in lyric_tilemap[i:i+8]]) + "\n")
            f.write("Lyric_Tilemap_End:\n\nModeText_Maps:\n")
            for words in mode_maps: f.write("    dw " + ", ".join([f"${w:04X}" for w in words]) + "\n")
            f.write("StateText_Maps:\n")
            for words in state_maps: f.write("    dw " + ", ".join([f"${w:04X}" for w in words]) + "\n")
            f.write("RegionText_Maps:\n")
            for words in region_maps: f.write("    dw " + ", ".join([f"${w:04X}" for w in words]) + "\n")
            f.write("NumberMaps_Top:\n")
            for i in range(0, 100, 10): f.write("    dw " + ", ".join([f"${w:04X}" for w in num_top[i:i+10]]) + "\n")
            f.write("NumberMaps_Bot:\n")
            for i in range(0, 100, 10): f.write("    dw " + ", ".join([f"${w:04X}" for w in num_bot[i:i+10]]) + "\n")

            f.write("\nArtist_GFX_Ptrs:\n")
            for i in range(total_tracks): f.write(f"    dl Track_{i}_Art\n    db $00\n")
            f.write("Title_GFX_Ptrs:\n")
            for i in range(total_tracks): f.write(f"    dl Track_{i}_Tit\n    db $00\n")
            f.write("\nLyric_Meta_Ptrs:\n")
            for i in range(total_tracks): f.write(f"    dl Track_{i}_Lyric_Meta\n")

            current_bank = 0x03
            current_offset = 0x8000
            f.write(f"\norg ${current_bank:02X}8000\n")

            for i, t in enumerate(self.tracks):
                if current_offset + 896 > 0xFFFF:
                    current_bank += 1
                    current_offset = 0x8000
                    f.write(f"\norg ${current_bank:02X}8000\n")
                
                f.write(f"Track_{i}_Art:\n")
                art_w = artist_maps[i]
                for i_b in range(0, len(art_w), 16): f.write("    db " + ", ".join([f"${b:02X}" for b in art_w[i_b:i_b+16]]) + "\n")
                current_offset += 896

                if current_offset + 896 > 0xFFFF:
                    current_bank += 1
                    current_offset = 0x8000
                    f.write(f"\norg ${current_bank:02X}8000\n")
                
                f.write(f"Track_{i}_Tit:\n")
                tit_w = title_maps[i]
                for i_b in range(0, len(tit_w), 16): f.write("    db " + ", ".join([f"${b:02X}" for b in tit_w[i_b:i_b+16]]) + "\n")
                current_offset += 896

                meta_size = 2 + len(lyric_times[i]) * 7
                if current_offset + meta_size > 0xFFFF:
                    current_bank += 1
                    current_offset = 0x8000
                    f.write(f"\norg ${current_bank:02X}8000\n")
                
                f.write(f"Track_{i}_Lyric_Meta:\n")
                f.write(f"    dw ${len(lyric_times[i]):04X}\n") 
                for j, (sec, ms) in enumerate(lyric_times[i]):
                    f.write(f"    dw ${sec:04X}, ${ms:04X}\n")   
                    f.write(f"    dl Track_{i}_Lyric_GFX_{j}\n") 
                current_offset += meta_size
                
                for j, lyc_w in enumerate(lyric_maps[i]):
                    if current_offset + len(lyc_w) > 0xFFFF:
                        current_bank += 1
                        current_offset = 0x8000
                        f.write(f"\norg ${current_bank:02X}8000\n")
                    f.write(f"Track_{i}_Lyric_GFX_{j}:\n")
                    for i_b in range(0, len(lyc_w), 16):
                        f.write("    db " + ", ".join([f"${b:02X}" for b in lyc_w[i_b:i_b+16]]) + "\n")
                    current_offset += len(lyc_w)

if __name__ == "__main__":
    app = SFC_MSU_Builder()
    app.mainloop()