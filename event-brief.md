# บันทึกโจทย์วันแข่งทางรอด

เติมจากสิ่งที่ผู้จัดประกาศวันงานและการแบ่งงานของทีม เปิดไฟล์นี้ให้ Kiro อ่านก่อนพัฒนา

- โจทย์ขยายและเกณฑ์ที่เปลี่ยน พร้อม REQ ID: ไม่มีโจทย์ขยาย ทำแอป Money Anywhere ตามที่เคยเดโม ใช้ REQ-01..REQ-11 และ `docs/competition/skillwar/qa-scenarios.json` ตามเดิม
- ขอบเขตเส้นทางสาธิต: เส้นแม่มีนบุรีตาม `Money-Anywhere-Event-Prompts.md` ยินยอม → persona จำลอง และเชื่อมหรือข้าม ThaID จำลอง → คุยเรื่องสิทธิและงาน → สิทธิที่ควรตรวจต่อและงาน → ผู้ใช้ยืนยันข้อเท็จจริงหรือบันทึกงาน → Home และแผน และ smoke บางนา
- P1 (lead/AI/QA), P2 (Flutter/Android), P3 (API/mock) และ P4 (pitch): P1 `p1-ai` ดูแล `contracts/event/ai/**`, `contracts/openapi.yaml`, `event-brief.md` · P2 `p2-mobile` ดูแล `app/**` · P3 `p3-backend` ดูแล `contracts/starter-server.cjs`, `contracts/event/backend/**`, `contracts/fixtures/**` · P4 ดูแลเด็ค
- ข้อมูลที่ใช้ แหล่งที่มา ผู้ตรวจ และวันที่ตรวจ: catalogue งาน `docs/entities/database-script/demo/catalogue.db` (DEMO / MOCK), บริการ กทม. `bangkok-services.db` (ค้น 27 พ.ย. 2569, curated_reference), เคส `contracts/fixtures/minburi-pitch-demo.json` (สมมติ)
- รายการโค้ดเตรียมไว้และข้อมูลที่จะเปิดเผยแก่กรรมการ: ไฟล์ตั้งต้นตาม `STARTER-INVENTORY.json` ข้อมูล persona งาน และสิทธิเป็น DEMO / MOCK
- ที่อยู่ API ที่ใช้ทดสอบและรุ่นโมเดล (เก็บ credential นอก Git): API `http://127.0.0.1:8080` · provider OpenAI Responses API (`AI_API_STYLE=responses`) · model `gpt-4o-mini` · key อยู่ใน `.env` เท่านั้น
- SHA เริ่มต้น, SHA ที่ล็อก, วันและเวลา build, APK และ API URL: SHA เริ่มต้น `3c52179` · SHA ที่ล็อก: (รอ) · APK: (รอ)
- หลักฐานส่งให้ P4: คำขอทดสอบ, aiStatus และ tool ที่เห็นจริง, ผลค้น/เขต, ป้าย mock, save/เปิดแผน, ภาพหน้าจอ, และข้อจำกัดที่จะบอกตอน pitch: (รอหลังรวม API + AI)
- สิ่งที่ยังตรวจไม่ได้หรือใช้ fallback: ยังไม่ได้รัน HTTP checker `--require-live` เพราะรอ P3 เชื่อม chat routes · Android รอ P2
- ลิงก์ repo, Activity Log JSON, deck และ backup video: repo https://github.com/otonzgd2/Thang-Rod · อื่น ๆ (รอ)
