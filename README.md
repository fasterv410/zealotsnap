# Zealot Snap

แอพจับภาพหน้าจอบน menu bar สำหรับ macOS 15 ขึ้นไป กด `⇧⌘1` เลือกส่วนที่ต้องการ แล้ว paste ได้ทันที แต่งภาพต่อได้ในกรอบเดียวกัน แอพไม่ต่อเน็ต และภาพอยู่ในเครื่องเท่านั้น

![แต่งภาพในกรอบที่จับ มีลูกศร ข้อความ กรอบ ตัวเลขลำดับ และแถบปิดข้อมูล](docs/images/edit.png)

## ติดตั้ง

ใช้ได้ทั้ง Mac ชิป Apple และ Intel

1. ดาวน์โหลดไฟล์ `.dmg` จาก [Releases](https://github.com/fasterv410/zealotsnap/releases/latest)
2. เปิดไฟล์ แล้วลาก Zealot Snap ไปที่ Applications
3. เปิดแอพ macOS จะเตือน เพราะแอพยังไม่ได้ผ่านการรับรอง (notarize) จาก Apple ให้กด Done
4. ไปที่ System Settings > Privacy & Security เลื่อนลงไปกด **Open Anyway**
5. เปิดสิทธิ์ Screen Recording ให้ Zealot Snap ตามที่แอพบอก

ถ้าไม่สบายใจกับข้อ 4 ให้ build เองจากซอร์สแทน

อัปเดต: ลากตัวใหม่ทับตัวเดิม แล้วทำข้อ 4 อีกครั้ง ถ้าจับภาพไม่ได้ ให้ลบ Zealot Snap ออกจากรายการ Screen Recording แล้วอนุญาตใหม่

### Build จากซอร์ส

ต้องมี Xcode ที่ใช้ Swift 6.2 ขึ้นไป และใบรับรอง Apple Development ใน Keychain

```bash
git clone https://github.com/fasterv410/zealotsnap.git
cd zealotsnap
sh scripts/build-app.sh --install
```

คำสั่งสุดท้าย build, sign, วางแอพใน `~/Applications` แทนตัวเดิม แล้วเปิดให้ ครั้งแรกต้องเปิดสิทธิ์ Screen Recording ให้ Zealot Snap ใน System Settings

## จับภาพ

กด `⇧⌘1` หน้าจอจะหยุดนิ่ง แล้วเลือกได้ 3 แบบ

| การกระทำ | ผลลัพธ์ |
|---|---|
| ลาก | จับพื้นที่ |
| คลิก | จับหน้าต่าง |
| Enter | จับเต็มจอ |
| Esc | ยกเลิก |

ภาพเข้า clipboard ทันที กด Esc เพื่อปิดแล้ว paste ได้เลย

## แต่งภาพ

| เครื่องมือ | ใช้ทำอะไร |
|---|---|
| สี | เลือกสีของเครื่องมือ |
| Arrow, Pen, Box, Text | ลูกศร เส้นวาดมือ กรอบ และข้อความ |
| Redaction | แถบทึบสีดำปิดข้อมูล |
| Spotlight | เน้นพื้นที่ ส่วนอื่นมืดลง |
| Step | วางเลขลำดับ 1, 2, 3 |
| Move frame | ลากกรอบไปจับตำแหน่งอื่นบนจอเดียวกัน |
| Crop | ตัดขอบภาพ |

- Enter หรือปุ่มกลมขวาสุด: copy ภาพที่แต่งแล้วและปิด
- Esc: ปิดโดยไม่เปลี่ยน clipboard ยกเว้นเพิ่งใส่ Redaction ซึ่งจะ copy ภาพที่ปิดข้อมูลแล้วแทน
- `⌘Z` และ `⇧⌘Z`: undo และ redo
- Delete: ลบสิ่งที่เลือกอยู่

ปิดกรอบแล้วแก้ซ้ำไม่ได้

## ไฟล์ภาพ

- เก็บที่ `~/Pictures/ZealotSnap` เป็น PNG ที่รวมการแต่งแล้ว ชื่อแบบ `Screen Shot 2569-10-05 at 4.30.23 PM.png`
- ลบอัตโนมัติเมื่อครบ 30 วัน ถ้าอยากเก็บไว้ ให้เปลี่ยนชื่อไฟล์หรือทำสำเนา แอพจะไม่ลบไฟล์นั้น
- เมนูของแอพแสดงทุกภาพ ภาพล่าสุดอยู่บนสุดและเลื่อนดูภาพเก่าได้ copy, ลบ หรือลากไปวางในแอพอื่นได้

## ตั้งค่า

- **General:** เปลี่ยนปุ่มลัด, เปิดปิดเสียงจับภาพ, เปิดพร้อมเครื่อง, ล้างภาพทั้งหมด
- **About:** version และ Check for updates ตัวที่ดาวน์โหลดมาจะเปิดหน้า Releases ส่วนตัวที่ build เองจะเทียบกับ commit ในโฟลเดอร์ซอร์ส ให้ `git pull` ก่อนเช็ก

## พัฒนา

```bash
swift test
```

สร้างไฟล์ `.dmg` สำหรับแจก:

```bash
sh scripts/release.sh
```

- `Sources/SnapCore`: model, พิกัด, การวาดภาพ และ History
- `Sources/ZealotSnap`: แอพ
- [docs/design.md](docs/design.md): เอกสารออกแบบ
- [docs/adr](docs/adr): การตัดสินใจสำคัญ
- [CONTEXT.md](CONTEXT.md): คำศัพท์

เวลาจากกดปุ่มลัดถึงหน้าจอเลือกขึ้น ดูได้จาก log:

```bash
/usr/bin/log show --last 10m --predicate 'subsystem == "com.nonserx.zealot-snap"'
```

## License

[MIT](LICENSE) ใช้ แก้ไข fork และแจกจ่ายต่อได้ฟรี รวมถึงเชิงพาณิชย์ ขอแค่เก็บข้อความลิขสิทธิ์ไว้

ถ้า fork ไปแจกเอง ให้เปลี่ยน `com.nonserx.zealot-snap` เป็น bundle ID ของคุณทุกที่ในโปรเจกต์
