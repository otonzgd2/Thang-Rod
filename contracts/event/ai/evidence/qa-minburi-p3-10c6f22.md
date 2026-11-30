| ID | ผล | กรณี |
| --- | --- | --- |
| MB-1a | PASS | persona preview (GET) is mock and does not write |
| MB-1b | PASS | persona load (POST) sets Min Buri profile and mock facts |
| MB-2 | PASS | one message: benefit preview + job search, live AI, mock labels, house question |
| MB-3a | PASS | answer shows household card and does not write before confirm |
| MB-3b | PASS | reject writes nothing |
| MB-3c | PASS | confirm writes once, retry returns the same result, Home (/v1/money) shows the household item |
| MB-4a | FAIL | housekeeping and kitchen both shown |
| MB-4b | PASS | kitchen only: no housekeeping left |
| MB-4c | PASS | save then repeat confirm: one task |
| MB-5 | FAIL | equipment damaged but house not flooded: no household card, action records house=false |

### MB-4a FAIL
input: ขอดูงานแม่บ้านหรืองานครัวในมีนบุรี
```json
{
  "aiStatus": "ok",
  "tools": [
    "search_opportunities"
  ],
  "jobSearch": {
    "district": "มีนบุรี",
    "districtSource": "text",
    "skill": "ช่วยงานครัว",
    "skills": [
      "ช่วยงานครัว",
      "ทำความสะอาด"
    ],
    "excluded": 0,
    "resultCount": 6
  },
  "benefitLinks": [],
  "opportunityLinks": [
    {
      "id": "mock_bangkok_catalogue_d34-job_part-02",
      "title": "พนักงานเสิร์ฟกะเย็น · เขตมีนบุรี",
      "dataStatus": "mock"
    },
    {
      "id": "mock_bangkok_catalogue_d34-job_part-06",
      "title": "ผู้ช่วยครัวช่วงเย็น · เขตมีนบุรี",
      "dataStatus": "mock"
    },
    {
      "id": "mock_bangkok_catalogue_d34-job_part-10",
      "title": "พนักงานจัดโต๊ะชั่วคราว · เขตมีนบุรี",
      "dataStatus": "mock"
    }
  ],
  "pendingActions": [
    {
      "tool": "create_task",
      "label": "บันทึก \"พนักงานเสิร์ฟกะเย็น · เขตมีนบุรี\" เข้าแผนของฉัน"
    },
    {
      "tool": "create_task",
      "label": "บันทึก \"ผู้ช่วยครัวช่วงเย็น · เขตมีนบุรี\" เข้าแผนของฉัน"
    },
    {
      "tool": "create_task",
      "label": "บันทึก \"พนักงานจัดโต๊ะชั่วคราว · เขตมีนบุรี\" เข้าแผนของฉัน"
    }
  ],
  "reply": "พบงานทั้งหมด 6 รายการในเขตมีนบุรี ที่ทักษะช่วยงานครัว/ทำความสะอาด มีงานที่น่าสนใจ 3 รายการ ได้แก่:\n\n1. พนักงานเสิร์ฟกะเย็น – ค่าจ้างตามประกาศ 450–580 บาท/วัน (ข้อมูลตัวอย่าง)\n2. ผู้ช่วยครัวช่วงเย็น – ค่าจ้างตามประกาศ 450–590 บาท/วัน (ข้อมูลตัวอย่าง)\n3. พนักงานจัดโต๊ะชั่วคราว – ค่าจ้างตามประกาศ 440–570 บาท/วัน (ข้อมูลตัวอย่าง)\n\nหากสนใจสามารถกดบันทึกเข้าแผนได้เลยค่ะ\nรายการที่มีป้าย DEMO / MOCK เป็นข้อมูลตัวอย่าง ไม่ใช่ประกาศจริง"
}
```

### MB-5 FAIL
input: ร้านที่มีนบุรีโดนน้ำท่วม อุปกรณ์เสียหาย แต่บ้านไม่ท่วมค่ะ อยากเช็กสิทธิ
```json
{
  "aiStatus": "ok",
  "tools": [
    "preview_benefits",
    "search_bangkok_services"
  ],
  "benefitLinks": [],
  "opportunityLinks": [],
  "pendingActions": [
    {
      "tool": "update_facts",
      "label": "บันทึกข้อมูล: บ้านไม่ได้รับผลกระทบจากน้ำท่วม และ อุปกรณ์ประกอบอาชีพไม่เสียหาย"
    }
  ],
  "reply": "ขณะนี้ไม่พบสิทธิที่ควรตรวจสอบตามข้อมูลที่ยืนยันแล้วเกี่ยวกับน้ำท่วมและความเสียหายอุปกรณ์ หากมีคำถามเพิ่มเติมเกี่ยวกับความช่วยเหลือหรือบริการจากเขตมีนบุรี สามารถสอบถามได้ค่ะ"
}
```