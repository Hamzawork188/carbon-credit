# Supabase MCP Fix aur Android Studio Workflow

## 405 non-SSE error kyun aaya?

Pehle wala setup Supabase ka remote server use kar raha tha. Wo server Streamable HTTP par chalta hai, lekin Kilo ka purana remote tareeqa SSE (Server-Sent Events) expect kar raha tha. Dono match na honay ki wajah se server ne 405 Method Not Allowed diya aur Kilo baar baar restart karta raha.

Fix: Remote URL hata diya hai. Ab local stdio wala server chalega jo tumhari machine par npx se start hota hai. Ye tareeqa VS Code aur Android Studio dono ke liye reliable hai aur is mein restart loop nahi aana chahiye.

## Tumhein sirf ek cheez karni hai: Personal Access Token

1. Supabase Dashboard kholo: https://supabase.com/dashboard
2. Upar right side apne profile icon par click karo > Account Settings
3. Left side Access Tokens par jao > Generate new token
4. Naam do, maslan Kilo Local, aur token copy kar lo. Token sirf ek dafa nazar aata hai, ye sbp_ se shuru hota hai.
5. VS Code mein ye file kholo: .kilocode/mcp.json
6. Is line mein placeholder ki jagah apna token paste karo:
   "SUPABASE_ACCESS_TOKEN": "PASTE_YOUR_SUPABASE_PERSONAL_ACCESS_TOKEN_HERE"
7. File save karo.

Zaroori hifazat:
- Token chat mein kabhi mat bhejo, mujhe token ki zaroorat nahi hai, server khud use karega.
- Ye file .gitignore mein daal di gayi hai taake token GitHub par commit na ho.
- Agar token leak ho jaye to Dashboard > Account Settings > Access Tokens se usay revoke kar do aur naya bana lo.

## VS Code Kilo mein refresh kese karo?

1. Kilo panel kholo > MCP Servers
2. supabase server par Refresh / Restart dabao
3. Pehli dafa npx package download karega, 30 se 60 second lag sakte hain. Ye normal hai.
4. Jab server green / connected ho jaye to mujhe bolo: test query chalao
5. Main pehle tables list kar ke verify karunga, phir tum jo SQL kahoge read aur write dono main khud run karunga.

## Android Studio mein kaam kese hoga?

Android Studio aur VS Code dono ek hi project folder kholte hain: C:/carbon_credit
Is liye code ek hi hai, dono IDEs mein same files nazar aayengi.

Practical workflow ye rakho:

1. App chalana, emulator, debug, build: Android Studio se karo. Wahan Run button dabao, app chalega.
2. SQL, schema, tables, RLS policies, migrations: VS Code mein Kilo se mujh se karwao. Main MCP se khud queries run karunga aur zaroorat par migration files bhi bana dunga.
3. Main jo code ya SQL file banaunga wo same folder mein hogi, Android Studio mein khud refresh ho jayegi. Tum wahan se app dobara run kar ke test kar lena.

Android Studio mein Kilo extension nahi milta. Android Studio JetBrains par bana hai, wahan AI Assistant, Junie ya Gemini Code Assist hota hai. Un mein bhi MCP add ho sakta hai lekin un ke liye JetBrains AI ka login/subscription chahiye hota hai aur config ka rasta alag hota hai. Is liye sab se asaan aur free tareeqa yehi hai: SQL wala kaam VS Code Kilo se, app wala kaam Android Studio se.

Ek aur baat: Android Studio ka apna built-in MCP server Supabase ke liye nahi hai. Wo app aur device ko control karne ke liye hai. Us se confuse mat hona, Supabase ke liye upar wala local setup hi use hoga.

Agar tum sirf Android Studio hi use karna chahte ho to wahan neeche Terminal bhi hota hai. Main tumhein ready-made SQL file ya commands bana dunga, tum Android Studio ke Terminal mein paste karke run kar loge. Lekin main khud direct run karoon, is ke liye VS Code Kilo hi best hai.

## Full read/write hai, is liye ehtiyat

Ab setup full read/write hai, matlab main INSERT, UPDATE, DELETE aur migrations bhi chala sakta hoon. Koi bhi destructive query, maslan DELETE ya DROP, run karne se pehle main tumhein query dikha kar confirm karunga. Tumhare kehne par hi write hoga.
