# Zealot Snap

แอพจับภาพหน้าจอบน menu bar สำหรับ macOS 15 ขึ้นไป กด `⌘⇧1` เลือกส่วนที่ต้องการ แล้ว paste ได้ทันที

## ติดตั้ง

ต้องมี Xcode และใบรับรอง Apple Development ใน Keychain

```bash
sh scripts/build-app.sh --install
```

คำสั่งนี้ build, sign, วางแอพใน `~/Applications` แทนตัวเดิม แล้วเปิดให้ ครั้งแรกต้องเปิดสิทธิ์ Screen Recording ให้ Zealot Snap ใน System Settings

## ใช้งาน

| ตอนเลือก | ผลลัพธ์ |
|---|---|
| ลาก | จับพื้นที่ |
| คลิก | จับหน้าต่าง |
| Enter | จับเต็มจอ |
| Esc | ยกเลิก |

หลังปล่อยเมาส์ ลากในกรอบเพื่อย้ายไปจับตำแหน่งอื่นได้ ถ้าเลือกเครื่องมืออื่นอยู่ ให้กดไอคอนลูกศรสี่ทิศ (Move frame) ก่อน

ภาพเข้า clipboard ทันทีหลังเลือก กด Esc แล้ว paste ได้เลย หรือแต่งภาพแล้วกด Enter เพื่อ copy ภาพที่แต่งแล้ว

ภาพเก็บที่ `~/Pictures/ZealotSnap` เป็นไฟล์ PNG ที่รวมการแต่งแล้ว ชื่อแบบ `Screen Shot 2569-10-05 at 4.30.23 PM.png` และถูกลบเมื่อครบ 30 วัน

## พัฒนา

```bash
swift test
```

- `Sources/SnapCore`: model, พิกัด, การวาดภาพ และ History
- `Sources/ZealotSnap`: แอพ
- [docs/design.md](docs/design.md): เอกสารออกแบบ
- [CONTEXT.md](CONTEXT.md): คำศัพท์

เวลาจากกดปุ่มลัดถึง overlay ดูได้จาก log:

```bash
/usr/bin/log show --last 10m --predicate 'subsystem == "com.nonserx.zealot-snap"'
```
