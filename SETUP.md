# إعداد الأونلاين (مرة واحدة)

1. **Firebase → Authentication → Sign-in method**: فعّل `Anonymous`.
2. **Firebase → Realtime Database → Rules**: الصق محتوى `database.rules.json` ثم Publish.
   ⚠️ هذا يستبدل القواعد الحالية؛ إذا كان تطبيق آخر يستعمل نفس المشروع فأضف فقط قسم `rooms`.
3. **LiveKit Cloud → Settings → Keys**: أنشئ مفتاحًا جديدًا واحذف القديم (السر القديم أُرسل في محادثة).
4. **Vercel**: أنشئ مشروعًا من هذا المستودع واجعل `Root Directory` = `server`، وأضف:
   `LIVEKIT_URL` و `LIVEKIT_API_KEY` و `LIVEKIT_API_SECRET`.
5. **GitHub → Settings → Secrets and variables → Actions → Variables**: أضف
   `TOKEN_URL` = `https://<مشروعك>.vercel.app/api/token` ثم أعد تشغيل الـ workflow.

بدون الخطوتين 4 و5 تعمل الغرف والألعاب أونلاين، لكن الصوت لا يعمل.
