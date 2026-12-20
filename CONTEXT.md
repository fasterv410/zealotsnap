# Zealot Snap

แอพจับภาพหน้าจอบน macOS สำหรับใช้ส่วนตัว เน้นให้ได้ภาพพร้อม paste เร็วที่สุด แล้วค่อยแต่งภาพเมื่อจำเป็น

## Language

### การจับภาพ

**Frozen Screen**:
ภาพของทุกจอที่หยุดนิ่งไว้ ณ วินาทีที่กดปุ่มลัด
_Avoid_: Snapshot, overlay, live screen

**Selection**:
ส่วนที่ผู้ใช้เลือกจาก Frozen Screen เป็นพื้นที่ หน้าต่าง หรือเต็มจอ และอยู่ในจอเดียวเสมอ
_Avoid_: Region, area, crop

**Capture**:
ผลจากหนึ่ง Selection มีภาพต้นฉบับที่ไม่ถูกแก้เลย พร้อม Annotation และ Crop ของมัน
_Avoid_: Screenshot, shot, image

### การแต่งภาพ

**Editor**:
หน้าต่างสำหรับเปิด Capture เดิมจาก History มาแก้ ไม่ใช่การแต่งในกรอบ Selection ทันทีหลังจับภาพ
_Avoid_: Viewer, canvas

**Annotation**:
สิ่งที่วางทับ Capture และแก้ไขหรือลบภายหลังได้ ได้แก่ ลูกศร เส้นวาดมือ กรอบ ข้อความ Redaction, Spotlight และ Step
_Avoid_: Markup, drawing, layer

**Redaction**:
Annotation แบบแถบทึบ ใช้ปิดข้อมูลลับ
_Avoid_: Blur, pixelate, mask, hide

**Spotlight**:
Annotation ที่เน้นพื้นที่หนึ่งโดยทำให้ส่วนอื่นของภาพมืดลง ไม่ใช่การปิดข้อมูลลับ
_Avoid_: Focus, highlight, dim

**Step**:
Annotation แบบวงกลมมีเลขลำดับ ใช้บอกขั้นตอนบนภาพ
_Avoid_: Counter, badge, number

**Crop**:
ขอบเขตของ Capture ที่แสดงผล ไม่นับเป็น Annotation และไม่ตัดภาพต้นฉบับทิ้ง
_Avoid_: Trim, resize

### การเก็บและส่งออก

**Rendered Image**:
ภาพแบนที่รวม Capture, Crop และ Annotation แล้ว เป็นรูปแบบเดียวที่ออกไปนอกแอพ
_Avoid_: Final image, output, flattened

**History**:
ชุด Capture ที่แอพเก็บให้อัตโนมัติ แต่ละ Capture มีอายุ 30 วัน
_Avoid_: Library, gallery, saved

**Export**:
ไฟล์ Rendered Image ที่ผู้ใช้สั่งบันทึกออกไปเอง แอพไม่ติดตามและไม่ลบ
_Avoid_: Save, download
