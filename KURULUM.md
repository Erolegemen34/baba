# Kalıcı sunucu kurulumu (ücretsiz, ~10 dakika)

Sonuç: Site kendi adresinde 7/24 yayında olur, bilgisayar kapalıyken de güncellenir.
Adres: `https://KULLANICI-ADIN.github.io/baba/`

## Senin yapacakların

1. **GitHub'a üye ol:** https://github.com/signup
   E-posta, şifre ve kullanıcı adını sen gir. Kullanıcı adı site adresinde görünecek, ona göre seç.

2. **Yükleme anahtarı oluştur:** Şu linki aç (ayarlar hazır gelir):
   https://github.com/settings/tokens/new?scopes=repo,workflow&description=baba-yukleyici
   - "Expiration" kısmında **30 days** seç.
   - En alttaki yeşil **Generate token** düğmesine bas.
   - Çıkan `ghp_...` ile başlayan yazıyı kopyala.
   - Proje klasöründeki `.env` dosyasını Not Defteri ile aç.
   - `GITHUB_TOKEN=` satırının sonuna yapıştır ve kaydet.

3. **Bana "yükle" de.** Gerisini ben yaparım: depoyu açarım, dosyaları gönderirim ve siteyi açarım.

4. **API-Football anahtarını GitHub'a ekle:** Ben sana bir link vereceğim. O sayfada:
   - Name: `API_FOOTBALL_KEY`
   - Secret: API-Football anahtarın. Bu, `.env` dosyasındaki `API_FOOTBALL_KEY=` satırının sonundaki yazıdır.
   - **Add secret** düğmesine bas ve bana "ekledim" de.

## Nasıl çalışıyor

| Ne zaman | Ne yapılır | API isteği |
|---|---|---|
| Her sabah 10:00 (GitHub geciktirebilir) | Puan durumu ve gol krallığı (Wikipedia), 3 günlük bülten, sakatlar, tahminlerin hesaplanıp kilitlenmesi, haftanın listesi | ~6 + maç ayrıntıları |
| 12:00-03:00 arası, pratikte yaklaşık saatte bir (15 dakikaya ayarlı, GitHub seyreltiyor) | Canlı ya da 15 dk içinde başlayacak maç varsa skorları yeniler, kalan hakla maç ayrıntısı alır | 1-15 |

- Hafif güncelleme kalan isteği günün kalan maç saatlerine yayar: istek azalınca 30-45 dakikada bire seyrekleşir, 92'ye gelince durur ve ertesi gün (03:00) devam eder.
- API anahtarı GitHub'da şifreli saklanır; depoya ve siteye hiçbir zaman girmez.
- Site arama motorlarına kapalıdır (noindex). İsim ve yasal konular netleşince açarız.
- Depo herkese açık olmak zorunda (ücretsiz site için). İçinde sadece kod ve maç verisi var.

## Dostum Ligi (ortak tablo)

- Veritabanı: Supabase ücretsiz plan, proje `dostum-ligi` (GitHub hesabıyla giriş: https://supabase.com/dashboard).
- Tablolar ve güvenlik kuralları `dostum-ligi.sql` dosyasında. Başlamış maça tahmin kabul edilmez, lig silinemez.
- Uygulamadaki Supabase anahtarı "publishable" türündedir: herkese açık olması normaldir.
- 1 hafta hiç kullanılmazsa Supabase projeyi uyutur; panelden tek tıkla uyandırılır.

## Sonradan

- **Sayfayı değiştirmek:** `iddaaci-baba.html` dosyası değişince `github-yukle.ps1` tekrar çalıştırılır ve site birkaç dakikada yenilenir.
- **Çalışma kayıtları:** `https://github.com/KULLANICI-ADIN/baba/actions`
- **Ücretli API'ye geçince:** `.github/workflows/guncelle.yml` içindeki süreler kısaltılabilir (2-3 dakikada bir).
- **Kendi alan adı:** GitHub Pages ayarlarından bağlanır, ücretsiz SSL ile.
