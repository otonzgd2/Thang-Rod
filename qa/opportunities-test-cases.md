# QA: แท็บโอกาส (O01–O09)

ผู้ทดสอบ: P3 · backend `p3-backend` · แอปที่ทดสอบ: `origin/p2-mobile` @ `2a9d598` (โค้ดล่าสุดที่ P2 push)

ไฟล์ `app/test/opportunities_qa_test.dart` อยู่บน branch `p3-qa-opportunities` ซึ่งแตกจาก `p2-mobile` และเพิ่มแค่ไฟล์นี้ ไฟล์ไม่ได้อยู่บน `p3-backend` เพราะ import หน้าจอของ P2 (`screens.dart`, `details.dart`, `common.dart`) ซึ่งยังไม่มีบน `p3-backend` หรือ `main` ถ้าใส่ไว้ `flutter analyze` ใน `app/` จะพัง ให้ P2 merge `p3-qa-opportunities` เข้า `p2-mobile`

## วิธีรัน

```powershell
node --test "contracts/event/backend/test/*.test.cjs"          # backend: contracts/event/backend/test/opportunities.test.cjs
node contracts/event/backend/test/qa-app-servers.cjs            # backend สำหรับ QA แอป: 8091 และ 8092 (ไม่มีฐานบริการ กทม.)
git switch p3-qa-opportunities; cd app; flutter test test/opportunities_qa_test.dart   # รันบนโค้ดแอปของ P2
```

`opportunities_qa_test.dart` เรียก backend จริงใน `setUpAll` ด้วย path เดียวกับที่แอปสร้าง แล้วนำคำตอบนั้นไปแสดงบนหน้าจอของ P2 ค่าทุกค่าบนจอจึงมาจาก backend ไม่ได้มาจาก fixture ที่เขียนเอง ฐานของ `qa-app-servers.cjs` เป็นสำเนา scratch ที่ตั้งแถวคลองสานไว้สองแถว แถว `d01-job_full-01` หมดอายุ และแถว `d01-job_full-02` ลิงก์เสีย แถวมีนบุรีไม่ถูกแตะ

รูปแบบคำขอของแอป: `GET /v1/opportunities?area=bangkok&group=job&q=&district=&skill=&workMode=&limit=30` โดยไม่ส่งพารามิเตอร์ที่ว่าง

## ผลรวม

| ID | Backend (node:test) | แอป (widget test) | บนเครื่อง DT50 |
| --- | --- | --- | --- |
| O01 | PASS | PASS สำหรับจำนวน · BLOCKED สำหรับ lane tile (ไม่มีใน build นี้) | รอ APK |
| O02 | PASS | PARTIAL (ชิป ทำอาหาร แสดงแค่ 1 แถว) | รอ APK |
| O03 | PASS | FAIL (UI ยังไม่มี `opp-search` และ `district-chip`) | รอ APK |
| O04 | PASS | PASS | รอ APK |
| O05 | PASS | PASS | รอ APK |
| O06 | PASS | PASS | รอ APK |
| O07 | PASS | FAIL (O07c: ปุ่มหลัง 409) | รอ APK |
| O08 | PASS | FAIL (O08b: ค้นแล้วไม่แสดงผล) | รอ APK |
| O09 | PASS | ไม่มีส่วน UI | ไม่ต้องทดสอบบนเครื่อง |

## กรณีทดสอบ

### O01 เขตมาจากโปรไฟล์ และจำนวนงานเท่ากับ totalCount
- **ขั้นตอน:** ยินยอม (core) → โหลด persona `minburi-mother` → เปิดแท็บโอกาส
- **อินพุต:** `GET /v1/me/profile` แล้ว `GET /v1/opportunities?area=bangkok&group=job&district=มีนบุรี&limit=30`
- **คาดหวัง:** ช่องเขต (`district-input`) มีค่า มีนบุรี จำนวนที่แสดงเท่ากับ `totalCount` และ `X-Total-Count` และเท่ากับจำนวนแถวเมื่อไล่ทุก cursor
- **ผลจริง:**
  - backend: `district=มีนบุรี`, `totalCount=33`, `X-Total-Count=33`, หน้าแรก 30 แถว, ไล่ cursor ได้ 33 แถว
  - แอป: ช่องเขตเป็น มีนบุรี และแสดง "พบ 33 รายการ"
  - build `2a9d598` ยังไม่มี lane tile จึงตรวจได้แค่ข้อความ "พบ N รายการ"
- **ผล:** backend PASS · แอป: จำนวน PASS, lane tile BLOCKED (ส่งให้ P2)

### O02 ชิปทักษะ ทำอาหาร กับ ทำความสะอาด
- **ขั้นตอน:** แตะชิป ทำอาหาร แล้วแตะชิป ทำความสะอาด
- **อินพุต:** `...&district=มีนบุรี&skill=ทำอาหาร&limit=30` และ `...&skill=ทำความสะอาด...`
- **คาดหวัง:** แต่ละชิปคืนเฉพาะแถวที่มีทักษะนั้น และมีนบุรีมีงานครัวอย่างน้อย 2 แถวและงานแม่บ้านอย่างน้อย 2 แถว
- **ผลจริง:**
  - จำนวนแถว: ทำอาหาร 1, ช่วยงานครัว 3, รวมงานครัว 4, ทำความสะอาด 3 สองชิปไม่มีแถวซ้ำกัน
  - แอปส่ง `skill` ถูกต้อง และรายชื่อบนจอตรงกับ backend ทุกแถว ชิป ทำความสะอาด แสดง 3 แถว ชิป ทำอาหาร แสดง 1 แถว
- **ผล:** backend PASS · แอป PARTIAL: ข้อมูลมีงานครัว 4 แถว แต่ชิปในแอปเข้าถึงได้แค่ 1 แถว (ส่งให้ P2)
- **ข้อสังเกตถึง P2:** ชิป ทำอาหาร ในมีนบุรีมีแค่ 1 แถว งานครัวอีก 3 แถวมีทักษะ ช่วยงานครัว ถ้าเดโมจะโชว์งานครัวหลายแถว ควรเพิ่มชิป ช่วยงานครัว (`jobSkills` มีแค่ 2 ค่า)

### O03 คำค้น q กับเขตทำให้ผลแคบลง
- **ขั้นตอน:** พิมพ์ "ครัว" ในช่องค้น (`opp-search`) โดยเขตเป็น มีนบุรี
- **อินพุต:** `GET /v1/opportunities?area=bangkok&group=job&q=ครัว&district=มีนบุรี&limit=30`
- **คาดหวัง:** ผลน้อยกว่าการค้นด้วยเขตอย่างเดียวและด้วย q อย่างเดียว ทุกแถวมีคำว่า ครัว ใน title หรือ organization และ q ที่ไม่ตรงอะไรได้ 0
- **ผลจริง:**
  - backend: ค้นด้วยเขตอย่างเดียวได้ 33 แถว, q+เขตได้ 2 แถว (ผู้ช่วยครัวช่วงเย็น และผู้ช่วยครัวช่วงเช้า), q อย่างเดียวได้ 52 แถว, q ที่ไม่ตรงได้ 0 server ใช้ q จริง
  - แอป: ไม่พบ widget key `opp-search` และ `district-chip` แอปจึงไม่เคยส่ง q
- **ผล:** backend PASS · แอป FAIL ส่งให้ P2

### O04 ไม่พบงาน แล้วขยายเป็นทั้งกรุงเทพฯ
- **ขั้นตอน:** พิมพ์เขต บางบัวทอง แล้วกดค้น → เห็นการ์ดว่าง → แตะ "ขยายเป็นทั้งกรุงเทพฯ"
- **อินพุต:** `...&district=บางบัวทอง&limit=30` แล้ว `GET /v1/opportunities?area=bangkok&group=job&limit=30`
- **คาดหวัง:** ได้ 0 แถว, เห็นข้อความ "ไม่พบงานตามตัวกรองนี้" พร้อมปุ่ม "ขยายเป็นทั้งกรุงเทพฯ" และเมื่อขยายแล้วมีแถว
- **ผลจริง:**
  - ทั้ง 50 เขตของกรุงเทพฯ มีงาน (น้อยที่สุดเขตละ 30 แถว) กรณีว่างจึงใช้ชื่อพื้นที่นอกกรุงเทพฯ ที่ผู้ใช้พิมพ์เอง
  - บางบัวทองได้ 0, ขยายแล้วได้ 1533 แถว, แอปแสดง "พบ 1533 รายการ"
  - `skill=ปลูกผัก` ในมีนบุรีได้ 0 เช่นกัน
- **ผล:** PASS

### O05 ป้าย DEMO / MOCK
- **ขั้นตอน:** เปิดรายการมีนบุรี
- **อินพุต:** `...&district=มีนบุรี&limit=30`
- **คาดหวัง:** ทุกแถว mock มีป้าย DEMO / MOCK และหน้ามีบรรทัดเปิดเผยว่าเป็นข้อมูลตัวอย่าง
- **ผลจริง:**
  - backend: ตรวจ 63 แถว ทุกแถวมี `dataStatus=mock` และ `attribution="DEMO / MOCK"`
  - แอป: จำนวน `MockBadge` เท่ากับจำนวนแถว และมีบรรทัด "รายการที่มีป้าย DEMO / MOCK เป็นข้อมูลตัวอย่าง ไม่ใช่ประกาศจริง"
- **ผล:** PASS

### O06 หน้ารายละเอียด
- **ขั้นตอน:** เปิดรายละเอียดงานแม่บ้านแถวแรกในมีนบุรี → แตะ "ดูต้นทาง" → เปิดแถวที่ลิงก์เสีย
- **อินพุต:** `GET /v1/opportunities/mock_bangkok_catalogue_d34-job_part-10` และ `GET /v1/opportunities/mock_bangkok_catalogue_d01-job_full-02` (`link_status=broken`)
- **คาดหวัง:** ข้อมูลต่อไปนี้ตรงกับแถวใน DB: title, เขต, `money` (basis/min/max/unit), `conditions` และ provenance (provider, dataStatus, attribution, fetchedAt) ลิงก์ต้นทางเป็น http/https บน origin ของ API แถวลิงก์เสียแสดง "ต้นทางยังเปิดไม่ได้"
- **ผลจริง:**
  - ทุกฟิลด์ตรงกับแถว SQLite ค่าเงิน 440–570 บาท/วัน (สมมติ)
  - `sourceUrl` = `http://<api-origin>/docs/mockups/opportunity-info.html?id=...` หน้านี้ตอบ 200 และมี DEMO / MOCK ถ้าเรียกด้วย Host `10.0.2.2` (emulator) ลิงก์จะเปลี่ยนเป็น `http://10.0.2.2:<port>/...`
  - แอปแสดง "ค่าตอบแทนตามประกาศ: 440–570 บาท/วัน (สมมติ)" และ "DEMO / MOCK · ดึงเมื่อ <fetchedAt>" ตรงกับ backend แตะ "ดูต้นทาง" แล้วเปิด URL เดียวกันบน origin ของ API
  - แถวที่ลิงก์เสียมี `linkStatus=broken` แอปแสดง "ต้นทางยังเปิดไม่ได้" และไม่มีปุ่ม "ดูต้นทาง" แถวนี้ไม่ถูกส่งมาในผลค้น
- **ผล:** PASS

### O07 บันทึกจากหน้ารายละเอียด
- **ขั้นตอน:**
  - (a) บันทึกงานเดียวกันสองครั้ง โดยเปิดหน้ารายละเอียดใหม่ก่อนครั้งที่สอง
  - (b) เปิดงานที่หมดอายุ
  - (c) งานปิดรับหลังจากเปิดหน้าไว้แล้ว จากนั้นกดบันทึก
- **อินพุต:** `POST /v1/tasks {opportunityId}` พร้อม `Idempotency-Key: save-<id>` และ `GET /v1/opportunities/mock_bangkok_catalogue_d01-job_full-01`
- **คาดหวัง:** ได้ task id เดิม และ `/v1/tasks` มี 1 แถว งานที่ปิดรับหรือหมดอายุได้ 409 พร้อมข้อความไทย และปุ่มขึ้นว่า "ปิดรับแล้ว"
- **ผลจริง:**
  - (a) ได้ task id เดียวกันทั้งสองครั้ง และ `/v1/tasks` มี 1 แถว แอปแสดง "บันทึกไว้แล้ว" ทั้งสองครั้ง และส่ง `Idempotency-Key: save-<id>` ทั้งสองครั้ง
  - 409 จาก backend: ทั้งงานที่ปิดรับและหมดอายุได้ 409 `STALE_DATA` ข้อความ "ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก" และไม่สร้าง task
  - (b) หน้ารายละเอียดของงานหมดอายุคืน `status: expired` แอปแสดงชิป "ปิดรับแล้ว" และปุ่ม "ปิดรับแล้ว บันทึกไม่ได้" ที่กดไม่ได้
  - (c) แอปแสดงข้อความ 409 ถูกต้อง แต่ปุ่มยังขึ้นว่า "บันทึกเข้าแผน" และกดซ้ำได้
- **ผล:** backend PASS · แอป (a) PASS (b) PASS (c) FAIL ส่งให้ P2
- **แก้ฝั่ง backend ในรอบนี้:**
  - `GET /v1/opportunities/{id}` ของแถวที่เลย `expiresAt` เคยคืนเหมือนงานยังเปิดรับ ตอนนี้คืน `status: expired`
  - รองรับ `includeClosed=true` ตาม OpenAPI ถ้าไม่ส่งพารามิเตอร์นี้ งานที่ปิดรับยังได้ 404 ตามเดิม

### O08 เลนสิทธิ์ กทม.
- **ขั้นตอน:** แตะการ์ด "สิทธิและบริการของ กทม." → ค้น zzzzqqqq → ใช้ server ที่ไม่มีฐานบริการ
- **อินพุต:** `GET /v1/bangkok-services`, `GET /v1/bangkok-services?query=zzzzqqqq` และ `GET /v1/bangkok-services` บน 8092 (ตั้ง `BANGKOK_SERVICES_DB` เป็นไฟล์ที่ไม่มีอยู่)
- **คาดหวัง:** `available: true` มี 25 แถว แต่ละแถวมี sources และ researchedAt คำค้นที่ไม่ตรงแสดง "ไม่พบรายการ" ฐานหายได้ `available: false` แอปแสดง "ยังไม่พร้อม" และไม่มีแถวที่แต่งขึ้น
- **ผลจริง:**
  - backend: 25 แถว ทุกแถวมี source แบบ http/https, `researchedAt=2026-11-27` และ `dataStatus=curated_reference` คำค้นที่ไม่ตรงได้ `items: []` ฐานหายได้ `available: false` และ `items: []`
  - แอปตอนฐานพร้อม: แสดง notice, ชื่อครบ 25 แถว, "ค้นเมื่อ 2026-11-27" ครบ 25 แถว และปุ่มต้นทางครบทุก source
  - แอปตอนฐานหาย: แสดง "ฐานข้อมูลบริการ กทม. ยังไม่พร้อม" และไม่มีแถวใด
  - แอปตอนค้นคำที่ไม่ตรง: กดค้นแล้ว Flutter ขึ้น assertion "setState() callback argument returned a Future" ที่ `screens.dart:446` และไม่แสดง "ไม่พบรายการตามคำค้น"
- **ผล:** backend PASS · แอป: ฐานพร้อม PASS, ฐานหาย PASS, คำค้นที่ไม่ตรง FAIL ส่งให้ P2

### O09 แยก device และ restart
- **ขั้นตอน:** device A บันทึกงาน → device B ดูแผน → restart API → device A ดูแผนและบันทึกซ้ำ
- **อินพุต:** `POST /v1/tasks` พร้อม `Idempotency-Key` และ `GET /v1/tasks` โดยใช้ `X-Device-Id` ต่างกัน
- **คาดหวัง:** device B ไม่เห็นงานของ A หลัง restart device A ยังมี task เดิม และบันทึกซ้ำได้ id เดิม
- **ผลจริง:** task ของ A เป็น id เดิมหลัง restart, B มี 0 แถว และบันทึกซ้ำได้ id เดิม
- **ผล:** PASS

## แก้ฝั่ง backend ระหว่าง QA (`p3-backend`)

1. **รายละเอียดงานหมดอายุ:** แถวที่ active แต่เลย `expiresAt` แล้ว ตอนนี้คืน `status: expired` แอปจึงแสดง "ปิดรับแล้ว" ได้ (O07)
2. **`includeClosed=true`:** `GET /v1/opportunities/{id}` รองรับตาม OpenAPI ถ้าไม่ส่ง งานที่ปิดรับยังได้ 404
3. **ลำดับคำถามในเส้นน้ำท่วม (ไม่อยู่ใน O01–O09):** หลังรวม `main` ไฟล์ `chat.cjs` ของ P1 อ่าน `nextQuestion` ระดับบนสุดจาก `previewBenefits` ก่อน ค่านี้เรียงตามลำดับโปรแกรม เส้นแม่มีนบุรีจึงถาม `kidUnder6` แทนคำถามน้ำท่วมบ้าน ตอนนี้ถ้ามี fact ของเคสน้ำท่วมแล้ว จะถามคำถามของเคสนั้นก่อน ผู้ใช้ทั่วไปยังได้คำถามตามลำดับเดิม

## รายการส่ง P2 (UI)

| ID | คำขอ | คำตอบจาก backend | ที่แอปทำ | ที่ควรเป็น |
| --- | --- | --- | --- | --- |
| O03 | แอปส่งแค่ `GET /v1/opportunities?area=bangkok&group=job&district=มีนบุรี&limit=30` | ถ้าส่ง `&q=ครัว` จะได้ 2 แถว | ไม่มีช่องค้น `opp-search` และไม่มี `district-chip` | มีช่องค้นที่ส่ง `q` และมีชิปเขตตาม key ที่ระบุ |
| O01 | `GET /v1/opportunities?area=bangkok&group=job&district=มีนบุรี&limit=30` | `200` `totalCount: 33` | ไม่มี lane tile แสดงแค่ "พบ 33 รายการ" | lane tile ที่แสดงจำนวน = `totalCount` |
| O02 | `GET /v1/opportunities?area=bangkok&group=job&district=มีนบุรี&skill=ทำอาหาร&limit=30` | `200` `totalCount: 1` (แต่ `skill=ช่วยงานครัว` ได้ 3) | `jobSkills` (`screens.dart:183`) มีแค่ ทำอาหาร และ ทำความสะอาด | เพิ่มชิป ช่วยงานครัว เพื่อให้เห็นงานครัวมีนบุรีครบ 4 แถว |
| O07c | `POST /v1/tasks` header `Idempotency-Key: save-mock_bangkok_catalogue_d34-job_part-10` body `{"opportunityId":"mock_bangkok_catalogue_d34-job_part-10"}` | `409 {"code":"STALE_DATA","message":"ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก"}` | แสดงข้อความถูก แต่ปุ่มยังเป็น "บันทึกเข้าแผน" | หลัง 409 ให้ปุ่มเป็น "ปิดรับแล้ว บันทึกไม่ได้" และกดไม่ได้ (`details.dart` `_save`) |
| แผนของฉัน | `GET /v1/opportunities/<id ของงานที่ปิดรับแล้ว>` (`screens.dart:581` เปิดรายละเอียดจากแผน) | `404 {"code":"NOT_FOUND","message":"ไม่พบรายการนี้"}` ถ้าส่ง `?includeClosed=true` จะได้ `200` พร้อม `status: closed` | งานในแผนที่ปิดรับแล้วจะแสดงหน้า error | เปิดรายละเอียดจากแผนให้ส่ง `includeClosed=true` และแสดง "ปิดรับแล้ว" |
| O08b | `GET /v1/bangkok-services?query=zzzzqqqq` | `200 {"available":true,"items":[],"notice":"..."}` | assertion `setState() callback argument returned a Future` (`screens.dart:446`) จอไม่อัปเดต ปัญหานี้เกิดใน debug build ส่วน release build ไม่ตรวจ assert จึงอาจไม่เห็น ต้องยืนยันบน APK | เปลี่ยนเป็น `setState(() { _load = _fetch(); })` ทั้งใน `onSubmitted` และ `onRetry` จุดอื่นที่เป็นแบบเดียวกัน (`setState(() => x = <Future>)`): `screens.dart:450` (retry บริการ), `screens.dart:533` (โหลดแผนใหม่), `screens.dart:698` (ตรวจ health), `details.dart:64` และ `details.dart:231` (retry รายละเอียด), `onboarding.dart:187` (retry persona) |

ภาพหน้าจอ: widget test ไม่มีภาพหน้าจอ จะแนบภาพเมื่อทดสอบบน DT50 ด้วย APK จาก P2
