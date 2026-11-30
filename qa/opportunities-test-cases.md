# QA: แท็บโอกาส (O01–O09)

- **ผู้ทดสอบ:** P3
- **Backend:** `p3-backend`
- **แอปที่ทดสอบ:** `origin/p2-mobile` @ `f2879a7` (build ล่าสุดที่ P2 push ตอนทดสอบ) ตั้งแต่ `587dd7f` ถึง `f2879a7` P2 เปลี่ยนเฉพาะเสียงและแชต (`voice.dart`, `chat.dart`) ไม่ได้แตะแท็บโอกาส
- **ไฟล์ widget test:** `app/test/opportunities_qa_test.dart` อยู่บน branch `p3-qa-opportunities` ซึ่งแตกจาก `f2879a7` และเพิ่มแค่ไฟล์นี้
  - ไฟล์นี้ไม่ได้อยู่บน `p3-backend` เพราะ `app/lib` ของ `p3-backend` ยังมีแค่ `api.dart` และ `main.dart` ของ starter ถ้าใส่ไว้ `flutter analyze` ใน `app/` จะพัง ส่วน `main` (`5e2664c`) มีหน้าจอของ P2 แล้ว และหน้าจอแท็บโอกาส (`screens.dart`, `details.dart`) เหมือนกับ `p2-mobile` ทุกบรรทัด
  - บน `f2879a7` ไฟล์นี้ analyze ผ่าน ("No issues found") P2 จึง merge `p3-qa-opportunities` เข้า `p2-mobile` ได้โดย build ไม่พัง

## วิธีรัน

```powershell
# บน p3-backend
node --test "contracts/event/backend/test/*.test.cjs"          # backend: contracts/event/backend/test/opportunities.test.cjs
node contracts/event/backend/test/qa-app-servers.cjs            # backend สำหรับ QA แอป: 8091 และ 8092 (ไม่มีฐานบริการ กทม.)
# บน p3-qa-opportunities (หรือ p2-mobile หลัง merge)
cd app; flutter test test/opportunities_qa_test.dart
```

- **ข้อมูลที่แสดงบนจอ:** `opportunities_qa_test.dart` เรียก backend จริงใน `setUpAll` ด้วย path เดียวกับที่แอปสร้าง แล้วนำคำตอบนั้นไปแสดงบนหน้าจอของ P2 ค่าบนจอจึงมาจาก backend ไม่ได้มาจาก fixture ที่เขียนเอง
- **ฐานของ `qa-app-servers.cjs`:** เป็นสำเนา scratch ที่ตั้งแถวคลองสานไว้สองแถว แถว `d01-job_full-01` หมดอายุ และแถว `d01-job_full-02` ลิงก์เสีย แถวมีนบุรีไม่ถูกแตะ สองแถวนี้หายจากผลค้น จำนวนทั้งกรุงเทพฯ บน 8091 จึงเป็น 1531 ส่วน 8080 เป็น 1533
- **รูปแบบคำขอของแอป:** `GET /v1/opportunities?area=bangkok&group=job&q=&district=&skill=&workMode=&limit=30` โดยไม่ส่งพารามิเตอร์ที่ว่าง แท็บนี้เรียก `GET /v1/bangkok-services?query=<q>` ไปพร้อมกันด้วย

## ผลรวม

| ID | Backend (node:test) | แอป (widget test บน f2879a7) | บนเครื่อง DT50 |
| --- | --- | --- | --- |
| O01 | PASS | PASS | รอ APK |
| O02 | PASS | PASS (ข้อสังเกต: ชิป ทำอาหาร มีแค่ 1 แถวในมีนบุรี) | รอ APK |
| O03 | PASS | PASS | รอ APK |
| O04 | PASS | ผลแสดงถูก (O04b PASS) · เลือกเขตผ่านชิป FAIL (controller ถูก dispose) | รอ APK |
| O05 | PASS | PASS | รอ APK |
| O06 | PASS | PASS | รอ APK |
| O07 | PASS | PASS | รอ APK |
| O08 | PASS | PASS | รอ APK |
| O09 | PASS | ไม่มีส่วน UI | ไม่ต้องทดสอบบนเครื่อง |

**ผลการรัน:**
- `node --test "contracts/event/backend/test/*.test.cjs"`: 44/44 ผ่าน
- `chat.test.cjs` ของ P1: 29/29 ผ่าน
- `check-event-api --starter`: 2/2
- `flutter analyze` ไฟล์ QA: ไม่มีปัญหา
- `flutter test` ไฟล์ QA: ผ่าน 13 ล้ม 1 (O04: เลือกเขตผ่านชิป)

**ทดสอบบนเครื่องยังทำไม่ได้:** ยังไม่ได้รับ APK และเครื่องนี้ไม่มี AVD ชื่อ DT50 (มีแค่ `Medium_Phone_API_37.0`, `MoneyAnywhere_LAN_QA36_20261129`, `MoneyAnywhere_LAN_QA_20261129`) ภาพหน้าจอจะได้หลังทดสอบบนเครื่อง ส่วน widget test ไม่มีภาพหน้าจอ

## กรณีทดสอบ

### O01 เขตมาจากโปรไฟล์ และจำนวนบน lane tile เท่ากับ totalCount
- **ขั้นตอน:** ยินยอม (core) → โหลด persona `minburi-mother` → เปิดแท็บโอกาส
- **อินพุต:** `GET /v1/me/profile` แล้ว `GET /v1/opportunities?area=bangkok&group=job&district=มีนบุรี&limit=30`
- **คาดหวัง:** ชิปเขต (`district-chip`) แสดง มีนบุรี และตัวเลขบน lane tile หางาน เท่ากับ `totalCount` และ `X-Total-Count` และเท่ากับจำนวนแถวเมื่อไล่ทุก cursor
- **ผลจริง:**
  - backend: `district=มีนบุรี`, `totalCount=33`, `X-Total-Count=33`, หน้าแรก 30 แถว, ไล่ cursor ได้ 33 แถว
  - แอป: ชิปเขตเป็น มีนบุรี, lane tile หางาน แสดง 33 และมี "พบ 33 รายการ" การ์ดงาน 30 ใบตรงกับ backend ทุกชื่อ
- **ผล:** PASS

### O02 ชิปทักษะ ทำอาหาร กับ ทำความสะอาด
- **ขั้นตอน:** แตะชิป ทำอาหาร แล้วแตะชิป ทำความสะอาด
- **อินพุต:** `...&district=มีนบุรี&skill=ทำอาหาร&limit=30` และ `...&skill=ทำความสะอาด...`
- **คาดหวัง:** แต่ละชิปคืนเฉพาะแถวที่มีทักษะนั้น มีนบุรีมีงานครัวอย่างน้อย 2 แถวและงานแม่บ้านอย่างน้อย 2 แถว
- **ผลจริง:**
  - ทั้งสองชิปคืนเฉพาะทักษะของตัวเอง ไม่มีแถวซ้ำกัน และการ์ดบนจอตรงกับ backend
  - ชิป ทำความสะอาด ได้ 3 แถว ชิป ทำอาหาร ได้ 1 แถว (พนักงานเตรียมอาหาร)
  - งานครัวอีก 3 แถวในมีนบุรีมีทักษะ ช่วยงานครัว ซึ่งแอปไม่มีชิปให้เลือก ข้อมูลจึงมีงานครัว 4 แถว แต่ผู้ใช้เข้าถึงผ่านชิปได้แค่ 1 แถว
- **ผล:** PASS ตามโจทย์ ทั้งสองชิปคืนเฉพาะทักษะของตัวเอง งานครัว (ทำอาหาร ∪ ช่วยงานครัว) มี 4 แถว และงานแม่บ้านมี 3 แถว
- **ข้อสังเกต (รอเจ้าของตัดสิน):** ถ้าเดโมจะแตะชิป ทำอาหาร แล้วโชว์งานครัวหลายแถว ตอนนี้จะเห็นแค่ 1 แถว แก้ได้สองทาง
  - P2 เพิ่มชิป ช่วยงานครัว (`screens.dart:624`)
  - P3 ติดทักษะ ทำอาหาร ให้แถวครัวในข้อมูลตัวอย่าง (`contracts/fixtures/**`)

  P3 ยังไม่ได้แก้ข้อมูล เพราะการแก้จะเปลี่ยนจำนวนที่ P1 ใช้ในหลักฐาน

### O03 คำค้น q กับเขตทำให้ผลแคบลง
- **ขั้นตอน:** พิมพ์ "ครัว" ในช่อง `opp-search` แล้วกดค้น โดยเขตเป็น มีนบุรี
- **อินพุต:** `GET /v1/opportunities?area=bangkok&group=job&q=ครัว&district=มีนบุรี&limit=30` และ `GET /v1/bangkok-services?query=ครัว`
- **คาดหวัง:** ผลน้อยกว่าการค้นด้วยเขตอย่างเดียวและด้วย q อย่างเดียว ทุกแถวมีคำว่า ครัว ใน title หรือ organization และ q ที่ไม่ตรงอะไรได้ 0
- **ผลจริง:**
  - backend: ค้นด้วยเขตอย่างเดียวได้ 33 แถว, q+เขตได้ 2 แถว (ผู้ช่วยครัวช่วงเย็น และผู้ช่วยครัวช่วงเช้า), q อย่างเดียวได้ 52 แถว, q ที่ไม่ตรงได้ 0 server ใช้ q จริง
  - แอป: ส่ง `q=ครัว` ร่วมกับเขต, lane tile แสดง 2 และการ์ด 2 ใบตรงกับ backend
- **ผล:** PASS

### O04 ไม่พบงาน แล้วขยายเป็นทั้งกรุงเทพฯ
- **ขั้นตอน:**
  - (a) แตะ `district-chip` → พิมพ์ บางบัวทอง ใน `district-input` → ยืนยัน
  - (b) O04b: ตั้งเขตในโปรไฟล์เป็น บางบัวทอง แล้วเปิดแท็บ
  - จากนั้นแตะ "ขยายเป็นทั้งกรุงเทพฯ"
- **อินพุต:** `...&district=บางบัวทอง&limit=30` แล้ว `GET /v1/opportunities?area=bangkok&group=job&limit=30`
- **คาดหวัง:** ได้ 0 แถว, เห็นการ์ด "ไม่พบงานตามตัวกรองนี้" พร้อม "ขยายเป็นทั้งกรุงเทพฯ" และเมื่อขยายแล้วมีแถว
- **ผลจริง:**
  - ทั้ง 50 เขตของกรุงเทพฯ มีงาน (น้อยที่สุดเขตละ 30 แถว) กรณีว่างจึงใช้ชื่อพื้นที่นอกกรุงเทพฯ
  - backend: บางบัวทองได้ 0, ขยายแล้วได้ 1533 แถวบน 8080 (1531 บน 8091) และ `skill=ปลูกผัก` ในมีนบุรีได้ 0
  - แอป (b): lane tile แสดง 0, มีการ์ดว่างพร้อมปุ่มขยาย, แตะแล้วแสดง "พบ 1531 รายการ" และชิปเขตกลับเป็น "ทุกเขต"
  - แอป (a): ส่งคำขอบางบัวทองได้ แต่ตอนปิด sheet Flutter ขึ้น "A TextEditingController was used after being disposed" เพราะ `screens.dart:746` เรียก `edit.dispose()` ทันทีหลัง `showModalBottomSheet` คืนค่า ขณะที่ sheet ยังเล่นแอนิเมชันปิดและสร้าง `TextField` ใหม่
    - ใน debug build ทั้งแท็บโอกาสหายไป ทั้ง header และ lane tile
    - ถ้าลบบรรทัดนั้นใน scratch copy แล้ว O04 ผ่าน
    - release build ไม่ตรวจ assert อาการบนเครื่องจึงต้องดูบน DT50
- **ผล:** backend PASS · แอป: การแสดงผลว่างและการขยาย PASS · เลือกเขตผ่านชิป FAIL ส่งให้ P2

### O05 ป้าย DEMO / MOCK
- **ขั้นตอน:** เปิดรายการมีนบุรี
- **อินพุต:** `...&district=มีนบุรี&limit=30`
- **คาดหวัง:** ทุกแถว mock มีป้าย DEMO / MOCK และหน้ามีบรรทัดเปิดเผยว่าเป็นข้อมูลตัวอย่าง
- **ผลจริง:**
  - backend: ตรวจ 63 แถว ทุกแถวมี `dataStatus=mock` และ `attribution="DEMO / MOCK"`
  - แอป: การ์ด 30 ใบ แต่ละใบมี `MockBadge` 1 อัน และมีบรรทัด "รายการที่มีป้าย DEMO / MOCK เป็นข้อมูลตัวอย่าง ไม่ใช่ประกาศจริง"
- **ผล:** PASS

### O06 หน้ารายละเอียด
- **ขั้นตอน:** เปิดรายละเอียดงานแม่บ้านแถวแรกในมีนบุรี → แตะ "ดูประกาศต้นทาง" → เปิดแถวที่ลิงก์เสีย
- **อินพุต:** `GET /v1/opportunities/mock_bangkok_catalogue_d34-job_part-10` และ `GET /v1/opportunities/mock_bangkok_catalogue_d01-job_full-02` (`link_status=broken`)
- **คาดหวัง:** ข้อมูลต่อไปนี้ตรงกับแถวใน DB: title, เขต, `money` (basis/min/max/unit), `conditions` และ provenance (provider, dataStatus, attribution, fetchedAt) ลิงก์ต้นทางเป็น http/https บน origin ของ API แถวลิงก์เสียแสดง "ต้นทางยังเปิดไม่ได้"
- **ผลจริง:**
  - ทุกฟิลด์ตรงกับแถว SQLite
  - `sourceUrl` = `http://<api-origin>/docs/mockups/opportunity-info.html?id=...` หน้านี้ตอบ 200 และมี DEMO / MOCK ถ้าเรียกด้วย Host `10.0.2.2` (emulator) ลิงก์จะเปลี่ยนเป็น `http://10.0.2.2:<port>/...`
  - แอปแสดง:
    - title และค่าเขต
    - "440–570 บาท/วัน (สมมติ) (ตามประกาศ)"
    - เงื่อนไขครบทุกข้อ
    - "DEMO / MOCK · ดึงเมื่อ <วันที่>"
  - แตะ "ดูประกาศต้นทาง" แล้วเปิด URL เดียวกันบน origin ของ API
  - แถวที่ลิงก์เสียมี `linkStatus=broken` แอปแสดง "ต้นทางยังเปิดไม่ได้" และไม่มีปุ่มต้นทาง แถวนี้ไม่ถูกส่งมาในผลค้น
- **ผล:** PASS

### O07 บันทึกจากหน้ารายละเอียด
- **ขั้นตอน:**
  - (a) บันทึกงานเดียวกันสองครั้ง โดยเปิดหน้ารายละเอียดใหม่ก่อนครั้งที่สอง
  - (b) เปิดงานที่หมดอายุ
  - (c) งานปิดรับหลังจากเปิดหน้าไว้แล้ว จากนั้นกดบันทึก
- **อินพุต:** `POST /v1/tasks` header `Idempotency-Key: save-<id>` body `{"opportunityId":"<id>"}` และ `GET /v1/opportunities/mock_bangkok_catalogue_d01-job_full-01`
- **คาดหวัง:** ได้ task id เดิม และ `/v1/tasks` มี 1 แถว งานที่ปิดรับหรือหมดอายุได้ 409 พร้อมข้อความไทย และปุ่มขึ้นว่า "ปิดรับแล้ว"
- **ผลจริง:**
  - (a) ได้ task id เดียวกันทั้งสองครั้ง และ `/v1/tasks` มี 1 แถว แอปแสดง "บันทึกแล้ว" กับ "บันทึกในแผนของฉันแล้ว" ทั้งสองครั้ง และส่ง `Idempotency-Key: save-<id>` ทั้งสองครั้ง
  - 409 จาก backend: ทั้งงานที่ปิดรับและหมดอายุได้ 409 `STALE_DATA` ข้อความ "ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก" และไม่สร้าง task
  - (b) หน้ารายละเอียดคืน `status: expired` แอปแสดง "ปิดรับแล้ว" และปุ่ม "ปิดรับแล้ว บันทึกไม่ได้" ที่กดไม่ได้
  - (c) หลังได้ 409 แอปแสดงข้อความนั้น และปุ่มเปลี่ยนเป็น "ปิดรับแล้ว บันทึกไม่ได้" ที่กดไม่ได้
- **ผล:** PASS

### O08 เลนสิทธิ์ กทม.
- **ขั้นตอน:** แตะ lane สิทธิ์ กทม. → ค้น zzzzqqqq ในช่อง `opp-search` → ใช้ server ที่ไม่มีฐานบริการ
- **อินพุต:**
  - `GET /v1/bangkok-services`
  - `GET /v1/bangkok-services?query=zzzzqqqq`
  - `GET /v1/bangkok-services` บน 8092 ที่ตั้ง `BANGKOK_SERVICES_DB` เป็นไฟล์ที่ไม่มีอยู่
- **คาดหวัง:** `available: true` มี 25 แถว แต่ละแถวมี sources และ researchedAt คำค้นที่ไม่ตรงแสดง "ไม่พบรายการ" ฐานหายได้ `available: false` แอปแสดง "ยังไม่พร้อม" และไม่มีแถวที่แต่งขึ้น
- **ผลจริง:**
  - backend: 25 แถว ทุกแถวมี source แบบ http/https, `researchedAt=2026-11-27` และ `dataStatus=curated_reference` คำค้นที่ไม่ตรงได้ `items: []` ฐานหายได้ `available: false` และ `items: []`
  - แอปตอนฐานพร้อม: lane แสดง 25, แสดง notice, ชื่อครบ 25 แถว, "ค้นเมื่อ 2026-11-27" ครบ 25 แถว และปุ่มต้นทางครบทุก source
  - แอปตอนค้นคำที่ไม่ตรง: แสดง "ไม่พบรายการตามคำค้น"
  - แอปตอนฐานหาย: แสดง "ฐานข้อมูลบริการ กทม. ยังไม่พร้อม" และไม่มีแถวใด
- **ผล:** PASS

### O09 แยก device และ restart
- **ขั้นตอน:** device A บันทึกงาน → device B ดูแผน → restart API → device A ดูแผนและบันทึกซ้ำ
- **อินพุต:** `POST /v1/tasks` พร้อม `Idempotency-Key` และ `GET /v1/tasks` โดยใช้ `X-Device-Id` ต่างกัน
- **คาดหวัง:** device B ไม่เห็นงานของ A หลัง restart device A ยังมี task เดิม และบันทึกซ้ำได้ id เดิม
- **ผลจริง:** task ของ A เป็น id เดิมหลัง restart, B มี 0 แถว และบันทึกซ้ำได้ id เดิม
- **ผล:** PASS

## แก้ฝั่ง backend ระหว่าง QA (`p3-backend`)

1. **รายละเอียดงานหมดอายุ:** `GET /v1/opportunities/{id}` ของแถวที่ active แต่เลย `expiresAt` แล้ว ตอนนี้คืน `status: expired` แอปจึงแสดง "ปิดรับแล้ว" ได้ (O07b)
2. **`includeClosed=true`:** `GET /v1/opportunities/{id}` รองรับตาม OpenAPI ถ้าไม่ส่ง งานที่ปิดรับยังได้ 404
3. **ลำดับคำถามในเส้นน้ำท่วม (ไม่อยู่ใน O01–O09):** หลังรวม `main` ไฟล์ `chat.cjs` ของ P1 อ่าน `nextQuestion` ระดับบนสุดจาก `previewBenefits` ก่อน ค่านี้เรียงตามลำดับโปรแกรม เส้นแม่มีนบุรีจึงถาม `kidUnder6` แทนคำถามน้ำท่วมบ้าน ตอนนี้ถ้ามี fact ของเคสน้ำท่วมแล้ว จะถามคำถามของเคสนั้นก่อน ผู้ใช้ทั่วไปยังได้คำถามตามลำดับเดิม

## รายการส่ง P2 (UI, build f2879a7)

| ID | คำขอ | คำตอบจาก backend | ที่แอปทำ | ที่ควรเป็น |
| --- | --- | --- | --- | --- |
| O02 (ข้อสังเกต ไม่ใช่ FAIL) | `GET /v1/opportunities?area=bangkok&group=job&district=มีนบุรี&skill=ทำอาหาร&limit=30` | `200` `totalCount: 1` (ถ้าใช้ `skill=ช่วยงานครัว` จะได้ 3) | `jobSkills` (`screens.dart:624`) มีแค่ ทำอาหาร และ ทำความสะอาด | ให้เลือกระหว่าง P2 เพิ่มชิป ช่วยงานครัว หรือ P3 ติดทักษะ ทำอาหาร ในข้อมูล |
| O04 | `GET /v1/opportunities?area=bangkok&group=job&district=บางบัวทอง&limit=30` | `200` `totalCount: 0`, `items: []` | ตอนปิด sheet เลือกเขตเกิด "A TextEditingController was used after being disposed" (`screens.dart:746` `edit.dispose()` ทันทีหลัง sheet คืนค่า) ใน debug build ทั้งแท็บโอกาสหายไป | dispose controller หลังแอนิเมชันปิดจบ หรือย้าย controller ไปไว้ใน `State` ของ sheet |
| แผนของฉัน | `GET /v1/opportunities/<id ของงานที่ปิดรับแล้ว>` (`screens.dart:1320` เปิดรายละเอียดจากแผน) | `404 {"code":"NOT_FOUND","message":"ไม่พบรายการนี้"}` ถ้าส่ง `?includeClosed=true` จะได้ `200` พร้อม `status: closed` | งานในแผนที่ปิดรับแล้วจะแสดงหน้า error | ถ้าเปิดจากแผนให้ส่ง `includeClosed=true` และแสดง "ปิดรับแล้ว" |
| เล็ก | ปุ่ม retry ในหน้ารายละเอียด | ไม่เกี่ยว | `details.dart:122` และ `details.dart:365` เขียน `setState(() => _load = _fetch())` ซึ่งคืน Future ใน debug build จะเกิด assertion ตอนกด retry | `setState(() { _load = _fetch(); })` |

ภาพหน้าจอ: widget test ไม่มีภาพหน้าจอ จะแนบภาพเมื่อทดสอบบน DT50 ด้วย APK จาก P2
