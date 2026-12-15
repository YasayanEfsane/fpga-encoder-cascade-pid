// Yapay zekâ kullanım raporu (Türkçe): araçlar, eklentiler, kullanım özeti ve
// öğrencinin ekran görüntüsü yapıştıracağı istem kayıtları.
// Yalnızca açıkça istendiğinde derlenir:  .\build_report.ps1 -Only ai [-Force]
// Derleme var olan dosyanın üzerine yazar ve yapıştırılmış görüntüleri siler.
// Sayılar ve tarihler Claude Code oturum kayıtlarından (11–13 Aralık 2026,
// yerel saat UTC+3) çıkarılmıştır.
'use strict';

// One prompt record per page: heading, date/purpose line, two paste boxes, a fill-in line.
const BOX = 5000;   // twips; two boxes and the labels fill one A4 page
const BLANK = ' '.repeat(16);   // a highlighted blank to write on (plain spaces are trimmed)
const slot = (n, date, phase) => [
  { h3: `İstem ${n} – ${phase}`, pageBreak: true },
  { p: `**Tarih:** ${date}  **Amaç:** [[Bu istemle ne istediğinizi bir cümleyle yazın.]]`, align: 'left' },
  { p: '**İstem:**', keepNext: true },
  { paste: 'İstemin ekran görüntüsünü buraya yapıştırın (bu metni seçip Ctrl+V)', height: BOX },
  { p: '**Claude Code’un yanıtı ve sonucu:**', keepNext: true },
  { paste: 'Yanıtın ya da sonucun ekran görüntüsünü buraya yapıştırın (bu metni seçip Ctrl+V)', height: BOX },
  { p: '**Değerlendirme:** [[Bu adımda ne elde edildi; sonucu nasıl kontrol ettiniz?]]', align: 'left' },
];

const PROMPTS = [
  ['11.12.2026, 22:02', 'Proje başlangıcı', 'Kuadratür enkoder girdilerinden konum, hız ve ivme hesaplayan ve bunları PID ile denetleyen VHDL kodunun istenmesi'],
  ['11.12.2026, 22:04', 'Senaryonun kurgulanması', '“Kendimiz bir kurgu yaparak bu projeyi ilerletelim”: denetlenecek sistemin seçimi'],
  ['11.12.2026, 22:13', 'Geliştirme yöntemi', '“Subagent-driven”: plandaki görevlerin alt ajanlarla yürütülmesinin seçilmesi'],
  ['11.12.2026, 23:43', 'Birleştirme', '“Merge into main”: testleri geçen dalın ana dala birleştirilmesi'],
  ['12.12.2026, 17:11', 'Vivado ile çalışma', 'Claude Code’un Vivado ile ne kadarını kendi başına yapabileceğinin sorulması'],
  ['12.12.2026, 20:31', 'Son hata ayıklama', '“Check the last procedures, proceed for last debugging and polish the project”'],
  ['12.12.2026, 22:27', 'Kod incelemesi', '“Yes, review”: değişikliklerin hata avı için incelenmesi'],
  ['12.12.2026, 22:33', 'Raporun başlatılması', '“Report format will be Word in Turkish with another English copy”'],
  ['13.12.2026, 10:23', 'Ekran görüntüleri', 'Vivado’ya özgü ekran görüntülerinin alınması ve raporun genişletilmesi'],
  ['13.12.2026, 13:41', 'Raporun genişletilmesi', '“Word dosyalarını düzenlemeye başla … rapora yapılacak ekleme varsa kendin detaylı şekilde ekle”'],
  ['13.12.2026, 15:27', 'Vivado’da doğrudan deneme', '“Erişebiliyorsan Vivado’ya eriş, kendin dene”: boş dalga penceresi sorunu'],
  ['13.12.2026, 16:00', 'Kod alıntıları', '“Rapora kod satırı yazsak olur mu, kritik yerlerden belirtebiliriz”'],
];

module.exports = {
  lang: 'tr',
  meta: {
    file: 'FPGA_Servo_YZ_Kullanim_Raporu.docx',
    title: 'Yapay Zekâ Kullanım Raporu – FPGA Tabanlı Kuadratür Enkoder Çözümleme ve Kaskad PID',
    short: 'Yapay zekâ araç kullanımı ve istem kayıtları',
    description: 'Proje raporu eki: yapay zekâ kullanım raporu',
    author: '',
    langTag: 'tr-TR',
  },
  labels: {
    fig: 'Şekil', tab: 'Tablo', lst: 'Kod', lines: 'satır', toc: 'İçindekiler',
    placeholderTitle: 'Ekran görüntüsü eklenecek',
    placeholderFile: 'Kaydedilecek dosya:',
  },
  cover: {
    top: ['[[Üniversite Adı]]', '[[Fakülte Adı]]', '[[Bölüm Adı]]'],
    title: 'FPGA Tabanlı Kuadratür Enkoder Çözümleme ve Kaskad PID ile Konum, Hız ve İvme Kontrolü',
    subtitle: 'Yapay zekâ destekli geliştirme süreci: kullanılan araçlar, eklentiler ve istem kayıtları',
    kind: 'Proje Raporu Eki – Yapay Zekâ Kullanım Raporu',
    course: '[[Ders Kodu – Ders Adı]]',
    people: ['Hazırlayan: [[Ad Soyad]] ([[Öğrenci No]])', 'Danışman: [[Unvan Ad Soyad]]'],
    date: 'Aralık 2026',
  },
  body: [
    { toc: true },

    // ------------------------------------------------------------------ 1
    { h1: '1. Amaç ve Kapsam' },
    { p: "Bu belge, “FPGA Tabanlı Kuadratür Enkoder Çözümleme ve Kaskad PID ile Konum, Hız ve İvme Kontrolü” projesinde bir yapay zekâ kodlama asistanının, Anthropic’in **Claude Code** aracının, nasıl kullanıldığını kayıt altına alır. Hangi araçların ve eklentilerin hangi amaçla kullanıldığı, çalışmanın hangi aşamasında ne yapıldığı ve sonuçların nasıl doğrulandığı özetlenir. Bölüm 8’de öğrencinin verdiği istemlerin (prompt) ve alınan yanıtların ekran görüntüleri yer alır." },
    { p: "Belgedeki tarihler, sayılar ve araç adları, Claude Code’un bilgisayarda tuttuğu oturum kayıtlarından çıkarılmıştır. Kayıtlar 11–13 Aralık 2026 tarihli beş oturumu kapsar; saatler yerel saattir (UTC+3). Sarı vurgulu alanlar öğrenci tarafından doldurulacaktır." },
    { p: "Claude Code, sohbet eden bir modelden fazlasıdır: proje klasöründeki dosyaları okuyup değiştirebilen, komut çalıştırabilen ve sonuçlarına göre bir sonraki adımı seçebilen bir ajandır. Bu projede VHDL kodunu yazmış, GHDL ve Vivado’yu komut satırından çalıştırmış, test sonuçlarını okumuş ve raporu üretmiştir. Öğrenci ise isteği tanımlamış, kararları onaylamış, Vivado arayüzünde benzetimleri çalıştırıp ekran görüntülerini almış ve ara sonuçları kontrol etmiştir (Bölüm 6)." },

    // ------------------------------------------------------------------ 2
    { h1: '2. Çalışma Ortamı', noBreak: true },
    { tbl: { id: 'env', cap: 'Çalışma ortamı ve araçlar.', cols: [2.6, 3.6, 3.8],
      head: ['Bileşen', 'Kullanılan', 'Not'],
      rows: [
        ['Yapay zekâ asistanı', 'Claude Code (Claude masaüstü uygulaması, Code sekmesi)', 'Proje klasöründe dosya okuyup yazabilen, komut çalıştırabilen ajan'],
        ['Dil modelleri', 'Claude Opus 5.5 (ana çalışma); Claude Sonnet 5.5', 'Sonnet 5.5 kurulum oturumlarında, ana oturumun kısa bir bölümünde ve alt ajanların 18’inde kullanıldı'],
        ['İşletim sistemi', 'Windows 11', 'PowerShell ve Git Bash'],
        ['Benzetim', 'GHDL 6.0.0; Vivado 2026.2 simülatörü (xsim)', 'Birim ve kapalı çevrim testleri'],
        ['Sentez ve gerçekleme', 'AMD Vivado 2026.2, Artix-7 xc7a35t', 'Toplu (batch) akış ve GUI projesi'],
        ['Şekiller', 'Python 3 (numpy, matplotlib)', 'Benzetim kayıtlarından çizim'],
        ['Rapor', 'Node.js ve docx paketi; Microsoft Word', 'Word, içindekileri ve PDF kopyasını üretir'],
        ['Sürüm denetimi', 'Git (yerel depo)', 'Her adım ayrı bir commit'],
      ] } },

    // ------------------------------------------------------------------ 3
    { h1: '3. Kullanılan Eklentiler ve Skill’ler', noBreak: true },
    { p: "Claude Code’un yetenekleri eklentilerle (plugin) genişletilebilir. Bir eklenti, belirli bir iş türü için yazılmış talimat paketlerini (**skill**), alt ajan tanımlarını ve kancaları (hook) içerebilir. Bir skill çağrıldığında, o işin nasıl yapılacağını anlatan talimatlar Claude’un çalışmasına yüklenir; örneğin bir tasarımı kod yazmadan önce sorularla netleştirmek ya da her görevi ayrı bir alt ajana yaptırıp sonra gözden geçirmek." },
    { p: "Projeye başlamadan önce, 11 Aralık’taki kurulum oturumlarında şu eklentiler kuruldu ya da incelendi: **mattpocock-skills**, **everything-claude-code** (ecc 2.2.3; kancaları kapatıldı) ve **ui-ux-pro-max**; ayrıca GitHub komut satırı aracı (gh) hesaba bağlandı. Bu eklentiler kurulu olsa da skill’leri bu projede doğrudan çağrılmamıştır. Projede gerçekten çağrılan skill’ler ve amaçları Tablo {tab:skills} ile verilmiştir." },
    { tbl: { id: 'skills', cap: 'Projede çağrılan skill’ler.', cols: [2.2, 3, 3.6, 4.2], small: true,
      head: ['Eklenti', 'Skill', 'Ne işe yarar', 'Projede nerede kullanıldı'],
      rows: [
        ['superpowers', 'brainstorming', 'Fikri sorularla netleştirip onaylanmış bir tasarım belgesine dönüştürür', 'Uygulama senaryosunun kurgulanması ve gereksinimler; tasarım belgesi `docs/superpowers/specs/…-design.md` (11.12, 22:02)'],
        ['superpowers', 'writing-plans', 'Tasarımı adım adım, test edilebilir görevlerden oluşan bir uygulama planına çevirir', 'Yedi görevlik uygulama planı `docs/superpowers/plans/…-cascade-pid.md` (11.12, 22:09)'],
        ['superpowers', 'subagent-driven-development', 'Plandaki her görevi ayrı bir alt ajana yaptırır; her görevden sonra başka bir alt ajan şartnameye uygunluğu ve kod kalitesini inceler', 'Yedi RTL modülü ve test tezgâhları; 22 alt ajan çağrısı (Tablo {tab:agents})'],
        ['superpowers', 'finishing-a-development-branch', 'Testler geçtikten sonra dalın nasıl tamamlanacağına karar verdirir', '`feat/encoder-cascade-pid` dalının ana dala birleştirilmesi (11.12, 23:42)'],
        ['Claude Code (yerleşik)', 'dataviz', 'Grafiklerde tutarlı, erişilebilir renk paleti ve okunabilirlik kuralları', 'Vivado dalga görünümlerinin ve rapor şekillerinin renkleri (12.12)'],
        ['Claude Code (yerleşik)', 'code-review', 'Değişiklikleri doğruluk hataları için inceler ve bulguları listeler', 'Son hata ayıklama ve cilalama aşamasında inceleme (12.12, 22:27)'],
        ['anthropic-skills', 'docx', 'Word belgesi oluşturma ve düzenleme', 'Türkçe ve İngilizce proje raporları ve bu belge'],
        ['andrej-karpathy-skills', 'karpathy-guidelines', 'Kod yazarken genel ilkeler: basitlik, küçük ve hedefli değişiklik, doğrulanabilir hedef', 'Kurulum oturumunda incelendi (11.12)'],
      ] } },

    // ------------------------------------------------------------------ 4
    { h1: '4. Claude Code’un Araçları', noBreak: true },
    { p: "Claude Code işini araç çağrılarıyla yapar: bir dosyayı okumak, bir satırı değiştirmek ya da bir komutu çalıştırmak ayrı bir araç çağrısıdır. Tablo {tab:tools}, bu projede kullanılan araçları ve kayıtlardaki yaklaşık çağrı sayılarını verir. Komutlar Claude Code tarafından öğrencinin bilgisayarında çalıştırılmış, sonuçları (test çıktıları, Vivado raporları) yine Claude Code tarafından okunmuştur." },
    { tbl: { id: 'tools', cap: 'Kullanılan araçlar ve yaklaşık çağrı sayıları (ana proje oturumları).', cols: [3, 4.2, 4.6, 1.5], small: true, align: 'lllr',
      head: ['Araç', 'Ne işe yarar', 'Projedeki kullanımı', 'Çağrı'],
      rows: [
        ['Read, Grep, Glob', 'Dosya okuma ve içerikte arama', 'VHDL kaynakları, Vivado raporları, benzetim günlükleri, rapor metni', '≈ 370'],
        ['Edit, Write', 'Dosya değiştirme ve oluşturma', 'VHDL modülleri, test tezgâhları, betikler, rapor içeriği', '≈ 350'],
        ['PowerShell, Bash', 'Komut çalıştırma', 'GHDL testleri, Vivado toplu akışı, Python şekilleri, rapor derleme, git', '≈ 390'],
        ['Agent (alt ajan)', 'Bir görevi ayrı bir bağlamda yürüten ikinci bir Claude', 'Modüllerin uygulanması ve gözden geçirilmesi (Tablo {tab:agents})', '22'],
        ['Skill', 'Bir skill’in talimatlarını yükleme', 'Tablo {tab:skills}', '8'],
        ['WebSearch', 'Web araması', 'Vivado ücretsiz lisans kapsamı; dalga dosyasında analog görünüm sözdizimi', '3'],
        ['Computer use', 'Ekranı görüp fare ve klavyeyle bir uygulamayı kullanma', 'Vivado arayüzünde boş dalga penceresinin teşhisi, Vivado’nun yeniden başlatılması, s8 ekran görüntüsü', '≈ 60'],
        ['Görev listesi, özet, dosya gönderme', 'Uygulamada ilerleme listesi ve tur sonu özeti; dosyaları kullanıcıya iletme', 'Her çalışma turu; Word raporlarının iletilmesi', '≈ 150'],
      ],
      note: 'Sayılar 13.12.2026 tarihli kayıtlardan sayılmış ve yuvarlanmıştır; kurulum oturumları dahil değildir.' } },
    { p: "Alt ajanlar, subagent-driven-development skill’inin gereği olarak kullanılmıştır. Ana Claude her görev için bir uygulayıcı alt ajan başlatmış, iş bitince ayrı bir alt ajana şartnameye uygunluk ve kod kalitesi incelemesi yaptırmış, bulunan sorunlar düzeltildikten sonra yeniden inceletmiştir (Tablo {tab:agents})." },
    { tbl: { id: 'agents', cap: 'Alt ajan çağrıları (11.12.2026, 22:15–23:38).', cols: [4.2, 2.2, 2.2, 1.6], small: true, align: 'llll',
      head: ['Görev', 'Uygulama', 'İnceleme', 'Yeniden inceleme'],
      rows: [
        ['0: araç zinciri ve `servo_pkg`', 'Sonnet 5.5', 'Sonnet 5.5', '—'],
        ['1: giriş filtresi ve çözücü', 'Sonnet 5.5', 'Sonnet 5.5', 'Sonnet 5.5'],
        ['2: örnekleme darbesi ve kestirici', 'Sonnet 5.5', 'Sonnet 5.5', 'Sonnet 5.5'],
        ['3: PID çekirdeği', 'Sonnet 5.5', 'Sonnet 5.5', 'Sonnet 5.5'],
        ['4: kaskad denetleyici', 'Sonnet 5.5', 'Sonnet 5.5', 'Sonnet 5.5'],
        ['5: PWM üreteci', 'Sonnet 5.5', 'Sonnet 5.5', '—'],
        ['6: üst modül ve kapalı çevrim testi', 'Opus 5.5', 'Sonnet 5.5', 'Sonnet 5.5'],
        ['Son inceleme: dalın tamamı', '—', 'Opus 5.5', '—'],
        ['Son inceleme düzeltmeleri', 'Opus 5.5', '—', 'Opus 5.5'],
      ],
      note: 'Toplam 22 çağrı: 18’i Claude Sonnet 5.5, 4’ü Claude Opus 5.5 ile.' } },

    // ------------------------------------------------------------------ 5
    { h1: '5. Kullanım Özeti' },
    { p: "Tablo {tab:phases}, çalışmayı aşamalara ayırır: öğrencinin her aşamadaki isteği, Claude Code’un yaptığı iş ve sonucun nasıl doğrulandığı. Ayrıntılar proje raporunda ve git geçmişindedir (25 commit)." },
    { tbl: { id: 'phases', cap: 'Çalışmanın aşamaları.', cols: [2.3, 1.9, 3.4, 4.6, 3], small: true,
      head: ['Aşama', 'Tarih', 'Öğrencinin isteği', 'Claude Code’un yaptığı', 'Doğrulama'],
      rows: [
        ['Hazırlık', '11.12, 19:52–21:42', 'Eklentilerin kurulması, GitHub bağlantısı', 'Eklentileri inceledi ve kurdu; everything-claude-code (ecc) kancalarını kapattı; gh ile hesap bağlantısına yardım etti', '—'],
        ['Gereksinim ve tasarım', '11.12, 22:01–22:13', 'Enkoderden konum, hız ve ivme kestirip PID ile denetleyen VHDL tasarımı; senaryonun kurgulanması', 'Sorularla senaryoyu netleştirdi (sanal 12 V DC motor, 1000 PPR, 10 kHz denetim); tasarım belgesi ve yedi görevlik plan yazdı', 'Öğrencinin onayı'],
        ['Uygulama', '11.12, 22:13–23:43', 'Alt ajanlarla geliştirme; ana dala birleştirme', 'Yedi modül ve test tezgâhlarını alt ajanlarla yazdırdı ve inceletti; son incelemedeki sorunları düzeltti', 'GHDL’de 7/7 test geçti'],
        ['Araç kurulumu', '11.12–12.12', 'Vivado sürümü ve lisansı', 'Ücretsiz lisansın Artix-7 için yeterli olduğunu araştırdı', 'Vivado kuruldu (öğrenci)'],
        ['Sentez ve zamanlama', '12.12, 17:11–22:30', 'Vivado ile sentez, uyarıların denetimi, son hata ayıklama ve cilalama', 'Toplu sentez ve gerçekleme akışı, GUI projesi betiği; 100 MHz zamanlamasını sağladı ve uyarıları temizledi; Vivado simülatörü için dalga görünümleri; kod incelemesi', 'Vivado raporları: WNS +0,584 ns; testler yeniden geçti'],
        ['Rapor', '12.12, 22:33 – 13.12', 'Türkçe Word rapor ve İngilizce kopyası', 'Rapor iskeleti, şekiller, tablolar; ekran görüntüsü talimatları; duyarlılık benzetimleri; kod alıntıları', 'Her derlemede PDF sayfaları gözle kontrol edildi'],
        ['Ekran görüntüleri', '13.12, 10:23–13:41', 'Vivado’ya özgü ekran görüntüleri', 'Her görüntü için adım adım talimat ve Tcl komutları; gelen görüntüleri kontrol edip kırptı; altyazıları görüntülere göre düzeltti', 'Görüntüler öğrenci tarafından Vivado’da alındı'],
        ['Vivado arayüz sorunu', '13.12, 14:33–15:58', 'Boş dalga penceresi; “kendin dene”', 'Betikleri düzeltti; computer use ile Vivado’da sorunu teşhis etti, Vivado’yu yeniden başlattı, s8 görüntüsünü aldı', 'Değerler toplu benzetimle aynı'],
        ['Son düzenlemeler', '13.12, 16:00–16:40', 'Kod alıntıları; teslim; bu belge', 'Rapora kaynak dosyalardan okunan altı kod alıntısı ekledi; teslim paketi için yönerge verdi; bu belgeyi hazırladı', 'Sayfalar kontrol edildi'],
      ] } },

    // ------------------------------------------------------------------ 6
    { h1: '6. Doğrulama ve Öğrencinin Rolü' },
    { p: "Yapay zekânın ürettiği kod ve metin doğrudan kabul edilmemiş, şu yollarla doğrulanmıştır:", keepNext: true },
    { ul: [
      'Her RTL modülü kendini denetleyen bir test tezgâhıyla GHDL’de sınanmış, testler her değişiklikten sonra yeniden çalıştırılmıştır (7/7 geçti).',
      'Kapalı çevrim testi Vivado simülatöründe de çalıştırılmış ve aynı sonuçları vermiştir.',
      'Zamanlama, kaynak ve güç değerleri Vivado’nun kendi raporlarından alınmıştır.',
      'Rapordaki şekiller benzetim kayıtlarından betiklerle çizilmiş; ekran görüntüleri Vivado’da alınmış ve altyazıları görüntülerle karşılaştırılmıştır.',
      'Rapordaki kod alıntıları derleme sırasında doğrudan kaynak dosyalardan okunur; elle kopyalanmamıştır.',
    ] },
    { p: "Süreçte yapay zekânın yanıldığı ya da ilk denemenin yetmediği yerler de olmuş ve bunlar testlerle ya da gözlemle yakalanmıştır:", keepNext: true },
    { ul: [
      'Geliştirme sırasında bulunup düzeltilen tasarım hataları proje raporunun 8.2 bölümünde listelenmiştir (ör. indeks sıfırlamasının hız kestirimini bozması).',
      'Vivado arayüzündeki boş dalga penceresi için önce betik düzeltildi; ekran incelendiğinde asıl nedenin uzun süre açık kalan Vivado oturumu olduğu anlaşıldı ve Vivado yeniden başlatılarak çözüldü.',
      'Rapor metninde integralin 30 ms’deki değeri 1019 yazılmıştı; ekran görüntüsündeki 1027 ile karşılaştırılınca düzeltildi.',
      'Claude Code’un kendi komut satırından başlattığı Vivado, arayüzde benzetimi derleyemedi (“Spawn failed”); Vivado masaüstü kısayolundan yeniden açılarak sorun aşıldı.',
    ] },
    { p: "Öğrencinin katkıları, kayıtlarda görüldüğü kadarıyla şunlardır:", keepNext: true },
    { ul: [
      'Proje konusunu ve dersin talimatını verdi; denetlenecek sistemin kurgulanmasına karar verdi.',
      'Yöntem ve sürüm kararlarını onayladı: alt ajanlarla geliştirme, ana dala birleştirme, commit’ler.',
      'Vivado’yu kurdu; projeyi arayüzde açtı, benzetimleri çalıştırdı ve s8 dışındaki tüm Vivado ekran görüntülerini aldı.',
      'Ara sonuçları kontrol etti, hata mesajlarını ve beklenmeyen görüntüleri bildirdi, raporun dilini ve kapsamını belirledi.',
      '[[Bu listeyi kendi katkılarınıza göre düzenleyin ya da genişletin.]]',
    ] },

    // ------------------------------------------------------------------ 7
    { h1: '7. Beyan', noBreak: true },
    { p: "*Dersin ya da üniversitenin yapay zekâ kullanımına ilişkin bir kuralı varsa bu bölümü ona göre düzenleyin.*" },
    { p: "[[Bu projede VHDL kodunun, test tezgâhlarının, betiklerin ve rapor metninin hazırlanmasında Claude Code yapay zekâ asistanından yararlandım. Kullanılan araçlar ve eklentiler bu belgede, verdiğim istemler ve alınan yanıtlar Bölüm 8’de gösterilmiştir. Proje konusunun belirlenmesi, tasarım kararlarının onaylanması, Vivado’daki benzetimler ve ekran görüntüleri ile sonuçların kontrolü tarafımdan yapılmıştır.]]" },
    { p: `Ad Soyad: [[${BLANK}]]    Tarih: [[${BLANK}]]    İmza: [[${BLANK}]]`, align: 'left' },

    // ------------------------------------------------------------------ 8
    { h1: '8. İstem ve Sonuç Kayıtları' },
    { p: "Bu bölümde çalışmanın her aşamasından seçilmiş istemler ve Claude Code’un yanıtları ekran görüntüsü olarak verilir. Tablo {tab:prompts}, kayıtlardaki önemli istemleri aşamalarına göre listeler; aşağıdaki istem bölümleri aynı sırayı izler. Ekran görüntülerini Claude masaüstü uygulamasındaki konuşmadan alabilirsiniz." },
    { p: "Kullanım:", keepNext: true },
    { ul: [
      'Kutunun içindeki metni seçin ve ekran görüntüsünü yapıştırın (Ctrl+V); kutu görüntüye göre büyür ve görüntü kutunun genişliğine sığdırılır.',
      'Uzun bir yanıtı birden fazla görüntüyle verebilirsiniz; ikinci görüntüyü ilkinin hemen altına yapıştırın.',
      'İstem eklemek için bir istem bölümünü (başlıktan değerlendirme satırına kadar) kopyalayıp yapıştırın; kullanmadığınız bölümleri silin.',
      'Bu belge yeniden oluşturulursa yapıştırılan görüntüler silinir; görüntüleri yapıştırmaya başladıktan sonra belgeyi yeniden oluşturmayın.',
    ] },
    { tbl: { id: 'prompts', cap: 'Kayıtlardaki önemli istemler.', cols: [0.6, 2.6, 2.8, 7], small: true, align: 'clll',
      head: ['#', 'Tarih', 'Aşama', 'İstem (özet)'],
      rows: PROMPTS.map(([d, ph, txt], k) => [String(k + 1), d, ph, txt]) } },
    ...PROMPTS.flatMap(([d, ph], k) => slot(k + 1, d, ph)),
  ],
};
