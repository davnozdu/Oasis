import re, collections
p='/Users/davnozdu/Downloads/Oasis/audit/dev/'
kb=0xffffffaada280000
rows=[]
for line in open(p+'kallsyms.txt'):
    q=line.split()
    if len(q)<3: continue
    try: a=int(q[0],16)
    except: continue
    name=q[2]; typ=q[1]
    rows.append((a,typ,name))
rows.sort()
CAT=[
 ('EPD driver core', re.compile(r'^onyx_epdc_')),
 ('TCON / FPGA', re.compile(r'^(onyx_tcon_|lfe5u_)')),
 ('Waveform', re.compile(r'^(onyx_waveform_|onyx_get_waveform|onyx_waveform|onyx_convert_waveform)')),
 ('Dither / AA / gamma', re.compile(r'^(onyx_dithering_processing|onyx_do_aa_processing|onyx_gamma_correction|onyx_ggg888|onyx_rgb888|onyx_rgb565|onyx_rgba_buf)')),
 ('Ext buffer / handwrite', re.compile(r'(extbuf|ext_buf|handwrite|sync_wb|sync_fb)')),
 ('A2 / refresh', re.compile(r'^(onyx_a2_|onyx_refresh_|onyx_android_refreash|onyx_upd_|epdc_refresh|epdc_send_frames|epdc_submit|epdc_set_|epdc_release|epdc_waveform|epdc_get_|epdc_lut|epdc_null|epdc_msg|epdc_open|epdc_mmap|epdc_ioctl|epdc_task|epdc_panel|epdc_debug|epdc_dsi|epdc_enable|epdc_fops)')),
 ('Backlight', re.compile(r'^onyx_bl_|^onyx_backlight_|^onyx_get_brightness|^onyx_set_brightness|^onyx_brightness')),
 ('MDP/DSI glue', re.compile(r'(mdss_mdp_epdc|sde_encoder_phys_vid_epdc|sde_plane_set_epdc|get_sde_kms_epdc|dsi_display_dev_has_epdc|dsi_panel_is_tcon|tcon_fb|tcon_init|tcon_cmd|tcon_sleep_time|tcon_update_cnt)')),
 ('TCON firmware blobs', re.compile(r'^_fw_')),
]
out=collections.OrderedDict((c,[]) for c,_ in CAT)
for a,t,n in rows:
    for c,rx in CAT:
        if rx.search(n):
            out[c].append((a,t,n)); break
lines=['# Символы ядра, относящиеся к дисплею (снято с работающей Palma, kbase=0x%x)'%kb,'']
lines.append('Смещение = адрес - kbase. Ядро 4.19.157-perf-g062d828d2705-dirty #74, сборка 2025-02-10;')
lines.append('образ boot_a идентичен работающему ядру по байтам (проверено чтением через модуль).')
lines.append('')
lines.append('Тип: T/t = код, d/b = данные, r = rodata.')
lines.append('')
for c,items in out.items():
    if not items: continue
    lines.append('## %s (%d)'%(c,len(items)))
    lines.append('')
    lines.append('```')
    for a,t,n in items:
        lines.append('%08x %s %s'%(a-kb,t,n))
    lines.append('```')
    lines.append('')
tot=sum(len(v) for v in out.values())
lines.insert(4,'Всего в базе: %d символов.'%tot)
open('/Users/davnozdu/Downloads/Oasis/kb/08-symbols.md','w').write('\n'.join(lines))
print('symbols written', tot)
for c,v in out.items(): print(c,len(v))
