# PDF Tools

SHUBHAM KUMAWAT ka personal PDF Tools Android app (Flutter).

Home screen par saare tools logo ke saath: Convert, Edit, Manage, Other.
Abhi chalne wale tools: **Split** (page thumbnails par tap karke chuno, lambe press se bada dekho, Continue se file banao, Add se dusri file, naam badlo), **Merge** (order drag karke badlo), **Image to PDF**.
Theme halka pastel hai. Har action (save, split, merge, delete, add, error...) par usi style ka animation aur sound aata hai; home par speaker button se sound band/on hota hai.
Photo watermark: apni photo `assets/me.jpg` naam se rakho to har PDF par photo wala watermark lagega, warna "SHUBHAM KUMAWAT" naam wala lagega.
Har output PDF par "SHUBHAM KUMAWAT" watermark lagta hai.

## APK banana
GitHub Actions se apne aap banta hai (`.github/workflows/apk.yml`).
Actions tab -> latest run -> Artifacts -> `pdf-tools-apk` download karo.

## Note
`syncfusion_flutter_pdf` package use hua hai — uske license terms padh lein
(community license ki shartein lagu hoti hain).
