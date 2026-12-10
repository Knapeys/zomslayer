# ZomSlayer

ZomSlayer, saf **Lua** ve **LÖVE2D v11.5** ile geliştirilmiş, DOOM esintili bir 2D top-down hayatta kalma ve aksiyon oyunudur. Zombilerle dolu bir haritada tek bir tabancayla başlar, daha güçlü silahlar bulur ve giderek sertleşen sürüye karşı olabildiğince uzun süre dayanmaya çalışırsın.

Hiçbir harici Lua kütüphanesi kullanılmamıştır. Yol bulma, JSON ayrıştırma ve ses sentezi dahil oyunun bütün mantığı bu depodaki Lua kodundan oluşur.

> Bu proje, **Programlama Dilleri Kavramları** dersi kapsamında Lua'nın tablo, metatable, closure ve modül gibi temel özelliklerini uygulamalı olarak göstermek için geliştirilmiştir.

## Oynanış Özellikleri

### Silahlar

Oyuna tabancayla başlanır, diğer iki silah haritada bulunur. Şarjör boşaldığında yeniden doldurma kendiliğinden başlar. Doldurma sırasında ateş edilemez, silah değiştirmek ise doldurmayı iptal eder.

| Yuva | Silah | Şarjör | Yedek mermi (başlangıç / en fazla) | Özelliği |
|:---:|---|:---:|:---:|---|
| 1 | Tabanca | 12 | ∞ | Tek ve isabetli atış |
| 2 | Pompalı Tüfek | 6 | 24 / 36 | 6 saçma, yakın mesafede yüksek hasar ve güçlü geri itme |
| 3 | Taramalı Tüfek | 30 | 90 / 150 | Çok hızlı, otomatik atış |

### Harita Eşyaları

Toplanan eşyalar 25–30 saniye sonra aynı yerde yeniden belirir. O an işe yaramayacak bir eşya (örneğin can doluyken can paketi) harcanmaz, yerde kalır.

| Eşya | Etkisi |
|---|---|
| Silah | Silahın kilidini açar ve ele alır. Silah zaten varsa yedek mermi verir. |
| Can Paketi (Medkit) | 35 can yeniler. |
| Mermi Kutusu | Tek kutu iki silahı da besler: pompalıya 12, taramalıya 45 yedek mermi. Yalnızca açılmış silahlar mermi alır. |
| Combat Stim (Adrenalin) | 7 saniye boyunca %45 daha hızlı hareket, iki kat atış hızı ve sınırsız mermi sağlar. |

### Zombiler

Tehdit seviyesi her 20 saniyede bir yükselir. Seviye arttıkça zombiler daha sık doğar, daha hızlı koşar ve daha zor ölür.

| Tür | Başlangıç canı | İlk görülme | Davranışı |
|---|:---:|:---:|---|
| Civilian | 85 | Oyun başı | Standart zombi |
| Jogger | 60 | 20. saniye | Dayanıksız ama hızlı koşucu |
| Brute | 260 | 45. saniye | Yavaş, çok dayanıklı, ağır hasarlı ve geri itilmesi zor |

### Vuruş Hissi

- Her silaha özgü ekran sarsıntısı ve silahın elde geri tepmesi
- İsabet alan zombilerin geri savrulması
- Oyun boyunca haritada kalan kan lekeleri
- Ölen zombilerden saçılan parçalar, duvar kıvılcımları, duman ve uçuşan kovanlar
- Tamamı kodla üretilen ses efektleri ve Combat Stim sırasında hızlanan synth-bas müziği

## Kontroller

| Tuş | İşlev |
|---|---|
| `W` `A` `S` `D` | Hareket |
| Fare | Nişan alma |
| Sol Tık | Ateş etme (basılı tutulabilir) |
| `1` `2` `3` | Tabanca, pompalı ve taramalı arasında geçiş |
| Fare Tekerleği | Sonraki veya önceki açık silaha geçiş |
| `R` | Şarjör değiştirme; Game Over ekranında yeniden başlatma |
| `M` | Müzik dahil bütün sesleri kapatma ve açma |

## Kurulum ve Çalıştırma

1. [LÖVE2D v11.5](https://love2d.org/) sürümünü kurun ve `love` komutunun `PATH` içinde olduğundan emin olun.
2. Depoyu klonlayıp oyunu başlatın:

   ```bash
   git clone https://github.com/Knapeys/zomslayer.git
   cd zomslayer
   love .
   ```

`love` komutu tanınmıyorsa proje klasörünü LÖVE uygulamasının üzerine sürükleyip bırakmak da yeterlidir.

## Teknik Mimari

### Modüler kapsülleme

`src/` altındaki her dosya yalnızca `local` değişkenler kullanır ve tek bir modül tablosu döndürür. Modülün iç durumu dışarıdan görünmez, global ad alanına hiçbir değişken sızmaz.

### Metatable ile prototip tabanlı kalıtım

Lua'da sınıf yoktur. `Zombie`, `Bullet`, `Pickup` ve `Player` nesneleri `setmetatable` ve `__index` ile kurulur: nesnede bulunmayan bir alan, prototip tablosunda aranır.

Aynı yöntem silahlarda da kullanılır. Oyuncunun elindeki silah yalnızca kendi mermisini saklar; hasar ve atış hızı gibi ortak değerleri `WEAPONS` tablosundan devralır ([`src/player.lua`](src/player.lua)):

```lua
weapon.__index = weapon

return setmetatable({
    magazine = weapon.magazineSize,
    reserve = weapon.startReserve or 0,
}, weapon)
```

### Closure'larla prosedürel ses sentezi

[`src/audio.lua`](src/audio.lua) içinde her ses, zamanı alıp bir örnek değeri döndüren bir fonksiyondur. `decay`, `lowPass`, `distort` ve `mix` gibi üst düzey fonksiyonlar bu sinyalleri birleştirip yeni closure'lar üretir. Osilatör fazı gibi durumlar closure'ın yakaladığı değişkenlerde (upvalue) tutulur:

```lua
local function decay(signal, rate)
    return function(t)
        return signal(t) * math.min(1, t / ATTACK_TIME) * exp(-rate * t)
    end
end
```

Bütün sesler oyun açılırken bir kez hesaplanır.

### Özyinelemeli JSON ayrıştırıcı

[`src/sprite.lua`](src/sprite.lua), karakter animasyonlarını tanımlayan JSON dosyalarını küçük bir özyinelemeli ayrıştırıcıyla okur. `parseValue` ve `parseObject` birbirini çağırarak iç içe nesneleri çözer. Ayrıştırıcı, bilinçli olarak yalnızca bu dosyaların kullandığı JSON alt kümesini destekler: nesneler, metinler ve sayılar.

### BFS akış alanı ile yol bulma

Her zombi için ayrı yol aramak yerine [`src/map.lua`](src/map.lua), oyuncunun bulunduğu karodan başlayan tek bir genişlik öncelikli arama (BFS) yapar ve her zemin karosunun oyuncuya uzaklığını hesaplar. Zombiler uzaklığı en düşük komşu karoya yürür, yolları açıksa doğrudan oyuncuya yönelir. Arama yalnızca oyuncu karo değiştirdiğinde yenilendiği için maliyeti zombi sayısından bağımsızdır.

Duvar çarpışmaları X ve Y eksenlerinde ayrı ayrı çözülür. Böylece karakterler duvarlara takılmak yerine duvar boyunca kayar.

### Bellek ve performans

- **Nesne havuzu:** [`src/effects.lua`](src/effects.lua) en fazla 600 partikülü baştan oluşturur. Ölen partikül son canlı partikülle yer değiştirir, yeni tablo oluşturulmaz.
- **Ses havuzu:** Her efekt için sabit sayıda `Source` kopyası bulunur ve sırayla kullanılır.
- **Statik harita `Canvas`'ı:** Harita bir kez çizilip görüntü olarak saklanır. Kan lekeleri doğrudan bu görüntüye işlendiği için sayıları arttıkça çizim yavaşlamaz.
- **Yükleme anında hazırlık:** Görsel, `Quad`, `Canvas` ve ses nesneleri oyun döngüsünde değil, yalnızca açılışta oluşturulur.
- **Kare mesafe:** Uzaklık karşılaştırmalarında gereksiz `math.sqrt` çağrılarından kaçınılır.

## Proje Dizin Yapısı

```text
zomslayer/
├── main.lua          Giriş noktası: oyun döngüsü, oyun durumu ve girdiler
├── conf.lua          Pencere ve LÖVE ayarları
├── src/
│   ├── audio.lua     Prosedürel ses sentezi, ses havuzu ve müzik
│   ├── bullet.lua    Mermi hareketi ve isabet kontrolü
│   ├── camera.lua    Oyuncuyu izleyen kamera ve ekran sarsıntısı
│   ├── effects.lua   Partikül havuzu: kan, parçalar, kıvılcım, duman, kovan
│   ├── map.lua       Oda düzeni, çarpışma, yol bulma ve harita canvas'ı
│   ├── pickup.lua    Harita eşyaları ve yeniden belirmeleri
│   ├── player.lua    Hareket, silahlar, mermi, can ve Combat Stim
│   ├── sprite.lua    JSON ayrıştırıcı, animasyonlar ve piksel desenleri
│   ├── ui.lua        HUD, nişangah ve Game Over ekranı
│   ├── utils.lua     Ortak matematik ve çarpışma fonksiyonları
│   └── zombie.lua    Zombi türleri, doğma, zorluk ve geri itme
└── assets/           Hollow Creek görsel paketleri
```

## Kaynaklar (Assets)

- **Görseller:** Karakterler, harita karoları ve arayüz öğeleri [maltyy](https://maltyy.itch.io) tarafından hazırlanan ücretsiz **Hollow Creek** paketlerinden alınmıştır (Gas Station, Survivors & Zombies, UI Kit). Bu görseller kendi lisanslarına tabidir ve ayrı bir asset paketi olarak yeniden dağıtılamaz. Koşullar, `assets/` altındaki her paketin `LICENSE.txt` dosyasındadır.
- **Silah ve eşya ikonları:** Lua tablolarındaki piksel desenlerinden oyun açılırken üretilir.
- **Sesler:** Depoda hiçbir ses dosyası yoktur. Bütün efektler ve müzik `src/audio.lua` tarafından sentezlenir.
