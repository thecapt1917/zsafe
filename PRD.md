zsafe — Product Requirements Document

Nama proyek: zsafe
Jenis proyek: Zig memory-safety library, tooling, dan static analysis framework
Status dokumen: Updated Draft
Versi PRD: 0.2.0
Target bahasa: Zig
Lisensi: TBD
Target utama: Membantu developer Zig menulis kode yang lebih aman terhadap kesalahan pengelolaan memori, lifetime, ownership, dan resource.

---

1. Ringkasan Produk

1.1. Apa itu zsafe?

"zsafe" adalah library dan tooling untuk membantu developer Zig membangun aplikasi dengan disiplin memory safety yang mendekati pola keamanan Rust.

Zig memberikan kontrol eksplisit terhadap alokasi memori, pointer, allocator, dan lifetime. Namun, Zig tidak memiliki sistem ownership dan borrow checker bawaan seperti Rust.

Akibatnya, beberapa kesalahan pengelolaan memori masih dapat terjadi, misalnya:

- Use-after-free.
- Double-free.
- Dangling pointer.
- Memory leak.
- Invalid pointer access.
- Buffer overflow.
- Penggunaan memori setelah lifetime berakhir.
- Kesalahan ownership akibat pointer yang disalin.
- Resource leak.
- Data race akibat akses memori bersama yang tidak tersinkronisasi.

zsafe bertujuan menyediakan abstraksi, konvensi pemrograman, runtime checks, dan static analysis untuk mengurangi risiko tersebut.

zsafe tidak akan mengklaim memiliki jaminan keamanan yang identik dengan Rust. Tujuannya adalah menyediakan lapisan keamanan tambahan yang dapat digunakan secara bertahap tanpa menghilangkan karakteristik low-level Zig.

1.2. Visi

Menjadikan Zig lebih mudah digunakan untuk membangun aplikasi low-level yang aman, terstruktur, dan mudah diaudit.

1.3. Misi

1. Menyediakan abstraksi ownership dan borrowing.
2. Membantu mengelola lifetime objek secara eksplisit.
3. Mengurangi kesalahan alokasi dan dealokasi memori.
4. Menyediakan container dengan API yang mengutamakan keamanan.
5. Mengisolasi operasi yang berisiko tinggi.
6. Membangun static analyzer untuk mendeteksi pola penggunaan memori yang berbahaya.
7. Menyediakan fondasi bagi integrasi editor dan Language Server Protocol (LSP).

---

2. Latar Belakang dan Permasalahan

2.1. Kondisi Memory Safety di Zig

Zig menyediakan sejumlah fasilitas yang membantu developer menulis kode lebih aman:

- Runtime safety checks.
- Allocator interface.
- Optional types.
- Error unions.
- Sentinel-terminated pointers.
- Slice dengan informasi panjang.
- Explicit allocation dan deallocation.
- Debug dan ReleaseSafe build modes.

Namun, fasilitas tersebut tidak membentuk sistem ownership dan borrowing statis seperti Rust.

Contohnya:

const allocator = std.heap.page_allocator;

const data = try allocator.alloc(u8, 100);
defer allocator.free(data);

Kode tersebut menggunakan pola pengelolaan memori yang eksplisit.

Developer tetap bertanggung jawab memastikan bahwa:

- Memori tidak digunakan setelah dibebaskan.
- Memori tidak dibebaskan dua kali.
- Pointer tidak keluar dari lifetime objek yang ditunjuk.
- Tidak ada referensi yang masih digunakan setelah owner dibebaskan.
- Akses mutable tidak menyebabkan konflik.
- Semua resource dibersihkan sesuai aturan.

Masalah ini semakin sulit ketika aplikasi menjadi besar dan memiliki banyak modul.

2.2. Masalah yang Ingin Diselesaikan

Masalah| Dampak| Solusi zsafe
Use-after-free| Akses ke memori yang sudah dibebaskan| Ownership tracking dan lifetime checks
Double-free| Kerusakan allocator atau memory corruption| Owned handle dan state validation
Dangling pointer| Pointer menunjuk ke objek yang tidak lagi valid| Borrowing API dan scope management
Memory leak| Penggunaan memori terus meningkat| Cleanup abstraction dan analyzer
Buffer overflow| Akses di luar batas buffer| Safe container dan bounds checks
Invalid ownership transfer| Dua bagian program menganggap dirinya sebagai owner| Explicit move API
Mutable aliasing| Beberapa referensi mutable mengakses objek yang sama| Borrowing discipline dan runtime checks
Resource leak| File, socket, atau resource lain tidak ditutup| Resource management abstraction
Data race| Akses bersama tanpa sinkronisasi| Safe synchronization abstraction

---

3. Tujuan Produk

3.1. Primary Goals

zsafe harus:

1. Menyediakan API ownership yang eksplisit.
2. Menyediakan API borrowed reference.
3. Menyediakan API mutable borrowing.
4. Membantu mendeteksi penggunaan handle yang sudah tidak valid.
5. Menyediakan safe containers.
6. Menyediakan pola pengelolaan allocator yang konsisten.
7. Menyediakan abstraction untuk resource cleanup.
8. Menyediakan static analyzer untuk pola kesalahan tertentu.
9. Memiliki dokumentasi yang menjelaskan batasan keamanan setiap API.
10. Tetap kompatibel dengan filosofi Zig dan tidak memerlukan perubahan pada compiler Zig.

3.2. Secondary Goals

Dalam pengembangan berikutnya, zsafe diharapkan mendukung:

- Compile-time validation untuk properti yang dapat diperiksa saat kompilasi.
- Lifetime analysis yang lebih luas.
- Ownership inference.
- Editor integration.
- Language Server Protocol.
- Build system integration.
- CI integration.
- Security diagnostics.
- Fuzz testing integration.

3.3. Non-Goals

zsafe tidak bertujuan:

- Mengubah Zig menjadi Rust.
- Mengimplementasikan compiler Zig baru.
- Mengklaim seluruh kesalahan memory safety dapat dicegah.
- Menghilangkan kebutuhan memahami pointer dan allocator.
- Menggantikan seluruh standard library Zig.
- Menghapus kebutuhan testing.
- Menjamin keamanan kode C atau FFI secara otomatis.
- Menjamin thread safety tanpa sinkronisasi yang benar.
- Menjadikan semua pointer mentah otomatis aman.

---

4. Target Pengguna

4.1. Primary Users

Zig Application Developers

Developer yang membangun aplikasi menggunakan Zig dan ingin mengurangi kesalahan pengelolaan memori.

Systems Programmers

Developer yang membangun:

- Operating system components.
- Networking software.
- Embedded applications.
- Game engines.
- Database engines.
- Runtime systems.
- Low-level libraries.

Library Authors

Developer yang ingin menyediakan API dengan ownership dan lifetime yang lebih jelas.

4.2. Secondary Users

- Security researchers.
- Compiler tooling developers.
- Static analysis developers.
- Maintainers proyek Zig.
- Developer yang sedang mempelajari memory safety.

---

5. Prinsip Desain

Semua bagian zsafe harus mengikuti prinsip berikut.

5.1. Explicit Over Implicit

Ownership transfer, allocation, deallocation, dan borrowing harus terlihat jelas di API.

Hindari operasi yang mengubah ownership secara diam-diam.

5.2. Safe by Default

API publik harus mengutamakan operasi yang memiliki batasan keamanan jelas.

Operasi raw pointer dan manual memory management harus ditempatkan pada API khusus yang menandakan risikonya.

5.3. Unsafe Operations Must Be Visible

Operasi yang tidak dapat divalidasi oleh zsafe harus memiliki batasan API yang jelas.

Contohnya:

const raw = owned.asRawUnsafe();

Nama "Unsafe" menjadi penanda bahwa pemanggil bertanggung jawab atas validitas pointer.

5.4. No False Guarantees

Dokumentasi harus membedakan:

- Jaminan yang diberikan oleh tipe dan compiler Zig.
- Validasi yang dilakukan saat runtime.
- Pemeriksaan yang dilakukan oleh static analyzer.
- Konvensi yang harus dipatuhi developer.
- Risiko yang tidak dapat diperiksa oleh zsafe.

5.5. Zig-Native Design

zsafe harus menggunakan fitur Zig secara natural:

- Generic types.
- Compile-time evaluation.
- Allocator interface.
- Error unions.
- Struct dan methods.
- Defer.
- Comptime reflection.
- Build system.

5.6. Incremental Adoption

Developer harus dapat menggunakan zsafe pada sebagian modul tanpa harus mengubah seluruh aplikasi.

---

6. Analisis Proyek Sejenis

Beberapa proyek open-source telah mengeksplorasi pendekatan yang berkaitan dengan memory safety di Zig.

Proyek-proyek tersebut menjadi referensi arsitektur, bukan bukti bahwa semua fitur zsafe sudah dapat diwujudkan dengan tingkat jaminan yang sama.

6.1. zust

Repository:

https://github.com/e-jerk/zust

Fokus yang dilaporkan proyek:

- Ownership abstractions.
- Comptime typestate.
- Box.
- Rc, Arc, dan Weak.
- Borrowing APIs.
- Containers.
- Analyzer.
- Transpiler.
- LSP.

Relevansi terhadap zsafe:

zust merupakan referensi penting untuk mengeksplorasi abstraksi ownership berbasis Zig dan comptime.

Hal yang perlu dipelajari:

- Bagaimana ownership direpresentasikan dalam tipe.
- Bagaimana state object dikelola.
- Bagaimana transfer ownership dilakukan.
- Bagaimana borrowing API dirancang.
- Bagaimana batasan sistemnya didokumentasikan.

6.2. CLR

Repository:

https://github.com/ityonemo/clr

Fokus yang dilaporkan proyek:

- Transpilation dan static analysis.
- Analisis menggunakan Zig AIR.
- Pemeriksaan use-before-assignment.
- Pemeriksaan use-after-free.
- Pemeriksaan stack pointer escape.
- Analisis properti tertentu pada program.

Relevansi terhadap zsafe:

CLR dapat menjadi referensi untuk desain analyzer yang memahami struktur program, bukan sekadar mencari pola teks.

Hal yang perlu dipelajari:

- Representasi intermediate.
- Alur analisis program.
- Data-flow analysis.
- Cara mengidentifikasi pointer escape.
- Cara menghasilkan diagnostic.

6.3. zbc

Repository:

https://github.com/ericsssan/zbc

Fokus yang dilaporkan proyek:

- Static analysis untuk Zig.
- Analisis lifetime.
- Analisis ownership.
- Deteksi masalah cleanup.
- Deteksi kemungkinan heap-use-after-free.

Relevansi terhadap zsafe:

zbc dapat menjadi referensi untuk analisis lifetime dan cleanup yang lebih mendalam.

Hal yang perlu dipelajari:

- Bagaimana analyzer membangun model lifetime.
- Bagaimana alokasi dan dealokasi dilacak.
- Bagaimana ownership diperkirakan.
- Bagaimana false positive ditangani.

6.4. OmniScope

Repository:

https://github.com/Timwood0x10/OmniScope

Fokus yang dilaporkan proyek:

- LLVM IR analysis.
- Memory safety analysis.
- Ownership analysis.
- Resource analysis.
- FFI risk analysis.
- Dukungan lintas bahasa, termasuk Zig.

Relevansi terhadap zsafe:

OmniScope relevan untuk eksplorasi analisis pada level LLVM IR, khususnya untuk melihat perilaku program setelah tahap kompilasi tertentu.

Hal yang perlu dipelajari:

- Analisis LLVM IR.
- Resource tracking.
- Ownership diagnostics.
- Analisis lintas bahasa.
- Integrasi dengan pipeline build.

6.5. Aegis

Repository:

https://github.com/pedronaugusto/aegis

Fokus yang dilaporkan proyek:

- Explicit safety types.
- Abstraksi untuk keamanan memory management di Zig.

Relevansi terhadap zsafe:

Aegis menjadi referensi untuk pendekatan tipe yang mengekspresikan batasan keamanan.

Salah satu hal penting yang perlu diperhatikan adalah keterbatasan yang muncul akibat pointer escape, copying, dan fitur bahasa yang memungkinkan developer melewati abstraksi keamanan.

6.6. Perbandingan

Proyek| Fokus utama| Relevansi untuk zsafe
zust| Ownership abstraction dan comptime| Desain ownership API
CLR| Static analysis dan Zig AIR| Arsitektur analyzer
zbc| Lifetime dan ownership analysis| Analisis memori
OmniScope| LLVM IR analysis| Analisis tingkat IR dan FFI
Aegis| Safety types| Desain tipe keamanan

6.7. Posisi zsafe

zsafe tidak perlu menyalin seluruh fitur proyek-proyek tersebut.

Strategi yang disarankan:

1. Mengembangkan library ownership dan borrowing yang mudah digunakan.
2. Menyediakan runtime validation untuk handle yang dikelola zsafe.
3. Mengembangkan analyzer secara terpisah dari library.
4. Menggunakan analisis berbasis source atau intermediate representation sesuai kemampuan dan stabilitas toolchain.
5. Menambahkan LSP setelah diagnostic analyzer cukup stabil.

zsafe harus memiliki dokumentasi yang jelas tentang fitur yang benar-benar dijamin dan fitur yang hanya bersifat best-effort.

---

7. Arsitektur Produk

zsafe dirancang menjadi tiga komponen utama.

                 +----------------------+
                 |     Zig Application  |
                 +----------+-----------+
                            |
                            v
                 +----------------------+
                 |      zsafe-lib       |
                 |                      |
                 | Ownership            |
                 | Borrowing            |
                 | Lifetime handles     |
                 | Safe containers      |
                 | Resource management  |
                 +----------+-----------+
                            |
                            v
                 +----------------------+
                 |    zsafe-analyzer    |
                 |                      |
                 | Ownership analysis   |
                 | Lifetime analysis    |
                 | Pointer analysis     |
                 | Cleanup analysis     |
                 | Diagnostics          |
                 +----------+-----------+
                            |
                            v
                 +----------------------+
                 |      zsafe-lsp       |
                 |                      |
                 | Editor diagnostics   |
                 | Code navigation      |
                 | Warning presentation |
                 +----------------------+

7.1. zsafe-lib

Library utama yang digunakan langsung oleh aplikasi Zig.

Tanggung jawab:

- Ownership abstractions.
- Borrowing abstractions.
- Lifetime handles.
- Safe containers.
- Allocator management.
- Resource cleanup.
- Runtime validation.

7.2. zsafe-analyzer

Static analyzer untuk mendeteksi kemungkinan kesalahan pengelolaan memori.

Tanggung jawab:

- Memeriksa pola ownership.
- Menganalisis lifetime.
- Mendeteksi pointer escape.
- Memeriksa cleanup.
- Mendeteksi penggunaan handle yang berpotensi tidak valid.
- Menghasilkan diagnostic.

7.3. zsafe-lsp

Komponen integrasi editor.

Tanggung jawab:

- Menampilkan diagnostic.
- Memberikan informasi tipe.
- Menampilkan warning.
- Memberikan informasi lokasi masalah.
- Mengintegrasikan analyzer dengan editor.

LSP bukan prioritas MVP.

---

8. Functional Requirements

8.1. Ownership System

ID: FR-001
Prioritas: P0

zsafe harus menyediakan abstraksi ownership yang eksplisit.

Jenis utama:

Owned(T)

Karakteristik:

- Merepresentasikan pemilik suatu objek.
- Memiliki tanggung jawab cleanup.
- Mendukung transfer ownership.
- Tidak menyediakan akses setelah ownership dilepaskan.
- Dapat menggunakan allocator yang ditentukan.

Contoh konseptual:

var value = try Owned([]u8).init(
    allocator,
    try allocator.dupe(u8, "hello"),
);

defer value.deinit(allocator);

Contoh ini bersifat ilustratif. API final harus memastikan bahwa allocator dan nilai yang dikelola tidak dapat digunakan dengan kombinasi yang tidak valid.

Acceptance Criteria

- Tersedia tipe "Owned(T)".
- Tersedia operasi initialization.
- Tersedia operasi deinitialization.
- Tersedia operasi ownership transfer.
- Dokumentasi menjelaskan siapa yang bertanggung jawab atas cleanup.
- Penggunaan handle setelah deinit dapat dideteksi sejauh kemampuan implementasi.

8.2. Borrowing System

ID: FR-002
Prioritas: P0

zsafe harus menyediakan abstraksi borrowed reference.

Jenis utama:

Borrowed(T)
BorrowedMut(T)

"Borrowed(T)":

- Merepresentasikan akses sementara.
- Tidak memiliki tanggung jawab membebaskan objek.
- Tidak boleh digunakan setelah lifetime owner berakhir.

"BorrowedMut(T)":

- Merepresentasikan akses mutable sementara.
- Harus mengikuti aturan borrowing yang ditetapkan API.
- Tidak boleh digunakan bersamaan dengan akses yang melanggar aturan abstraksi tersebut.

Contoh konseptual:

const borrowed = owner.borrow();

const value = borrowed.get();

Untuk mutable borrowing:

var borrowed = owner.borrowMut();

borrowed.get().append(...);

Acceptance Criteria

- Tersedia immutable borrowing.
- Tersedia mutable borrowing.
- API membedakan akses immutable dan mutable.
- Borrowed handle tidak melakukan free terhadap objek.
- Dokumentasi menjelaskan bahwa validitas borrow bergantung pada lifetime owner.
- Runtime validation digunakan jika lifetime tidak dapat dijamin secara statis.

8.3. Ownership Transfer

ID: FR-003
Prioritas: P0

zsafe harus mendukung perpindahan ownership yang eksplisit.

API konseptual:

const next_owner = try owner.move();

Persyaratan:

- Ownership lama tidak boleh digunakan kembali.
- Owner baru menjadi pemegang tanggung jawab cleanup.
- Transfer harus mudah dikenali saat membaca kode.
- Kegagalan operasi harus memiliki perilaku yang terdokumentasi.

Catatan:

Zig tidak menyediakan move semantics seperti Rust secara otomatis. Implementasi harus menggunakan desain tipe, state, dan API yang sesuai dengan kemampuan bahasa.

8.4. Lifetime Management

ID: FR-004
Prioritas: P0

zsafe harus menyediakan mekanisme untuk mengelola lifetime secara eksplisit.

Fitur:

- Scope-based lifetime.
- Lifetime token.
- Owner tracking.
- Borrow validation.
- Expiration detection.

Contoh konseptual:

var scope = Scope.init(allocator);
defer scope.deinit();

const value = try scope.create(MyStruct, .{});

Lifetime token dapat digunakan untuk membantu mendeteksi referensi yang sudah kedaluwarsa.

Namun, token runtime tidak otomatis membuktikan bahwa seluruh pointer mentah di dalam program masih valid.

Acceptance Criteria

- Scope memiliki lifecycle yang jelas.
- Resource yang dimiliki scope dibersihkan saat scope berakhir.
- Borrow yang terhubung ke scope dapat divalidasi.
- Penggunaan handle kedaluwarsa menghasilkan error atau diagnostic yang sesuai.
- Dokumentasi menjelaskan batasan pointer escape.

8.5. Safe Containers

ID: FR-005
Prioritas: P1

zsafe harus menyediakan container dengan API yang mengurangi risiko kesalahan memory management.

Target awal:

- SafeArray.
- SafeList.
- SafeMap.
- SafeString.
- SafeBuffer.

Contoh konseptual:

var list = try SafeArray(u32).init(allocator);
defer list.deinit();

try list.append(10);
try list.append(20);

const value = list.get(0);

Persyaratan:

- Bounds checking.
- Ownership yang jelas.
- Cleanup yang eksplisit.
- API tidak membocorkan pointer internal tanpa dokumentasi.
- Mutasi harus mengikuti aturan borrowing container.
- Invalidation behavior harus terdokumentasi.

8.6. Allocator Management

ID: FR-006
Prioritas: P0

zsafe harus menyediakan pola pengelolaan allocator yang konsisten.

Persyaratan:

- Mendukung allocator Zig.
- Tidak mengasumsikan satu allocator global.
- Mendokumentasikan allocator yang bertanggung jawab terhadap setiap alokasi.
- Memastikan deallocation menggunakan allocator yang sesuai.
- Mendukung allocator yang memiliki lifetime terbatas.
- Menghindari ownership ambiguity.

API harus memperjelas hubungan antara object dan allocator yang digunakan untuk mengelolanya.

8.7. Resource Management

ID: FR-007
Prioritas: P1

zsafe harus mendukung pengelolaan resource non-memory.

Contoh:

- File handles.
- Socket handles.
- Temporary resources.
- External library handles.

Konsep API:

var resource = try Resource(T).init(value);
defer resource.deinit();

Persyaratan:

- Cleanup eksplisit.
- Cleanup idempotency jika memungkinkan.
- Error handling yang jelas.
- Ownership transfer yang terdokumentasi.

8.8. Runtime Validation

ID: FR-008
Prioritas: P0

zsafe harus menyediakan runtime validation untuk abstraksi yang tidak dapat dijamin hanya dengan tipe.

Contoh validasi:

- Handle sudah di-deinit.
- Borrow sudah kedaluwarsa.
- Mutable borrow masih aktif.
- Owner sudah dipindahkan.
- Resource sudah ditutup.

Runtime validation dapat menggunakan metadata seperti:

- Generation counter.
- State flag.
- Scope token.
- Borrow counter.
- Shared control block.

Overhead harus diukur dan didokumentasikan.

8.9. Static Analyzer

ID: FR-009
Prioritas: P2

zsafe-analyzer harus mampu menganalisis pola kesalahan yang berhubungan dengan memory safety.

Target analisis:

1. Potential use-after-free.
2. Potential double-free.
3. Potential memory leak.
4. Potential dangling pointer.
5. Pointer escape.
6. Missing cleanup.
7. Invalid ownership transfer.
8. Suspicious mutable aliasing.
9. Resource leak.

Analyzer harus memberikan tingkat keyakinan atau kategori diagnostic.

Contoh:

warning[ZSAFE001]: possible use-after-free

Location:
  src/example.zig:42

Reason:
  The referenced owner may have been deinitialized
  before this access.

Suggestion:
  Review the ownership transfer and borrow lifetime.

Analyzer Design Requirements

- Memulai dari subset Zig yang dapat dianalisis secara andal.
- Mendukung source location.
- Memiliki diagnostic code yang stabil.
- Memiliki unit test untuk setiap rule.
- Membedakan error yang terbukti dari kemungkinan masalah.
- Mendokumentasikan false positive dan false negative.
- Tidak mengklaim cakupan penuh terhadap seluruh program Zig.

8.10. LSP Integration

ID: FR-010
Prioritas: P3

zsafe-lsp harus menyediakan integrasi editor.

Fitur:

- Diagnostics.
- Warning dan error.
- Source location.
- Informasi rule.
- Quick information tentang ownership.
- Integrasi dengan analyzer.

Fitur ini baru dikembangkan setelah format diagnostic analyzer stabil.

---

9. API Design

9.1. Public API

Struktur API konseptual:

const zsafe = @import("zsafe");

const Owned = zsafe.Owned;
const Borrowed = zsafe.Borrowed;
const BorrowedMut = zsafe.BorrowedMut;

const Scope = zsafe.Scope;

const SafeArray = zsafe.SafeArray;
const SafeString = zsafe.SafeString;
const SafeMap = zsafe.SafeMap;

9.2. API Naming

Nama API harus menunjukkan tindakan yang dilakukan.

Nama| Tujuan
"init"| Membuat objek
"deinit"| Membersihkan objek
"borrow"| Membuat immutable borrow
"borrowMut"| Membuat mutable borrow
"move"| Memindahkan ownership
"get"| Mengakses nilai
"isValid"| Memeriksa validitas handle
"clone"| Membuat salinan sesuai semantik tipe
"intoRawUnsafe"| Mengambil raw representation dengan tanggung jawab pemanggil

Nama dan signature final dapat berubah mengikuti keterbatasan Zig dan hasil evaluasi API.

9.3. Error Handling

zsafe harus menggunakan error handling yang natural bagi Zig.

Contoh error konseptual:

pub const Error = error{
    AlreadyDeinitialized,
    InvalidHandle,
    BorrowExpired,
    MutableBorrowConflict,
    OwnershipTransferred,
    InvalidLifetime,
};

Daftar error final harus disesuaikan dengan kebutuhan masing-masing modul.

---

10. Safety Model

Bagian ini merupakan dasar klaim keamanan zsafe.

10.1. Safety Levels

zsafe akan membagi fitur menjadi beberapa tingkat.

Level 0 — Raw Zig

Tidak ada jaminan tambahan dari zsafe.

Developer bertanggung jawab atas pointer, allocator, ownership, dan lifetime.

Level 1 — Safe API

Menggunakan abstraction zsafe.

Contoh:

- Owned.
- Borrowed.
- SafeArray.
- SafeString.

API membantu membuat aturan ownership lebih eksplisit.

Level 2 — Runtime Validated

Menggunakan runtime metadata untuk mendeteksi beberapa penggunaan handle yang tidak valid.

Contoh:

- Expired borrow.
- Deinitialized owner.
- Invalid generation.
- Conflicting mutable borrow.

Level 3 — Static Analysis

Menggunakan analyzer untuk mendeteksi kemungkinan masalah tanpa menjalankan program.

Level 4 — Extended Tooling

Menggunakan LSP, CI integration, dan analisis program yang lebih luas.

Level ini bukan tingkatan jaminan formal. Program dapat menggunakan fitur dari beberapa level sekaligus.

10.2. Batasan Fundamental

zsafe tidak dapat menjamin semua properti memory safety jika program masih dapat menggunakan:

- Raw pointer.
- "@ptrCast".
- "@alignCast".
- "@intToPtr" atau operasi pointer/integer yang tersedia pada versi Zig terkait.
- External C libraries.
- FFI.
- Inline assembly.
- Unsafe operations.
- Pointer yang keluar dari abstraction.
- Operasi concurrency yang tidak dikelola zsafe.

Karena itu, zsafe harus menyediakan dokumentasi dan batas API yang jelas.

10.3. Unsafe Boundary

Operasi berisiko harus dikelompokkan pada modul atau fungsi yang memiliki penanda eksplisit.

Contoh konseptual:

const raw = unsafe.intoRaw(owner);

Tujuannya adalah membuat bagian kode yang membutuhkan audit lebih mudah ditemukan.

Penanda "unsafe" pada nama API adalah konvensi desain zsafe, bukan keyword keamanan baru pada Zig.

---

11. Concurrency Safety

Prioritas: P2

zsafe harus mengeksplorasi abstraction untuk akses memori bersama.

Fitur yang direncanakan:

- Shared ownership.
- Atomic reference counting.
- Mutex-protected data.
- Read-write locking.
- Thread-safe resource handles.

Jenis konseptual:

Shared(T)
Arc(T)
Mutex(T)
RwLock(T)

Persyaratan:

- Sinkronisasi harus eksplisit.
- Atomic operation harus menggunakan memory ordering yang benar.
- Lifetime shared object harus terdokumentasi.
- Tidak boleh mengklaim thread safety hanya karena reference counting digunakan.
- Data race harus tetap menjadi perhatian utama.

Implementasi concurrency baru dilakukan setelah ownership dasar stabil.

---

12. Non-Functional Requirements

12.1. Performance

- Overhead runtime harus dapat diukur.
- Abstraksi tidak boleh menambahkan alokasi yang tidak perlu.
- Harus tersedia mode yang mengurangi runtime validation jika sesuai.
- Optimisasi tidak boleh menghilangkan pemeriksaan yang dibutuhkan untuk klaim safety pada konfigurasi terkait.

12.2. Portability

- Mengikuti platform yang didukung Zig.
- Tidak bergantung pada satu operating system.
- Menghindari asumsi ukuran pointer atau arsitektur tertentu.

12.3. Maintainability

- Modul harus terpisah.
- Public API harus terdokumentasi.
- Diagnostic code harus stabil.
- Perubahan API harus disertai changelog.
- Setiap fitur safety harus memiliki test.

12.4. Compatibility

- Menentukan rentang versi Zig yang didukung.
- Menguji setiap versi Zig yang dinyatakan kompatibel.
- Tidak mengasumsikan internal compiler API selalu stabil.
- Komponen analyzer yang menggunakan internal compiler API harus diisolasi.

12.5. Reliability

- Test harus mencakup normal behavior dan failure behavior.
- Runtime validation harus memiliki test khusus.
- Analyzer harus memiliki regression tests.
- Release harus melalui CI.

---

13. Project Structure

Struktur repository yang diusulkan:

zsafe/
│
├── README.md
├── LICENSE
├── build.zig
├── build.zig.zon
├── CHANGELOG.md
├── CONTRIBUTING.md
│
├── docs/
│   ├── overview.md
│   ├── safety-model.md
│   ├── ownership.md
│   ├── borrowing.md
│   ├── lifetime.md
│   ├── allocator.md
│   ├── unsafe-boundary.md
│   ├── analyzer.md
│   └── limitations.md
│
├── src/
│   ├── zsafe.zig
│   │
│   ├── core/
│   │   ├── owned.zig
│   │   ├── borrowed.zig
│   │   ├── borrowed_mut.zig
│   │   ├── scope.zig
│   │   ├── lifetime.zig
│   │   └── error.zig
│   │
│   ├── memory/
│   │   ├── allocator.zig
│   │   ├── allocation.zig
│   │   └── validation.zig
│   │
│   ├── containers/
│   │   ├── safe_array.zig
│   │   ├── safe_list.zig
│   │   ├── safe_map.zig
│   │   ├── safe_string.zig
│   │   └── safe_buffer.zig
│   │
│   ├── resource/
│   │   ├── resource.zig
│   │   └── cleanup.zig
│   │
│   └── sync/
│       ├── shared.zig
│       ├── mutex.zig
│       └── rwlock.zig
│
├── analyzer/
│   ├── src/
│   ├── rules/
│   ├── diagnostics/
│   └── tests/
│
├── lsp/
│   └── src/
│
├── examples/
│   ├── ownership.zig
│   ├── borrowing.zig
│   ├── lifetime.zig
│   ├── safe_array.zig
│   └── resource_management.zig
│
└── tests/
    ├── core/
    ├── memory/
    ├── containers/
    ├── resource/
    └── integration/

Struktur ini bersifat target jangka menengah. MVP tidak harus langsung mengimplementasikan semua direktori.

---

14. Development Roadmap

Phase 0 — Research and Design

Tujuan:

Memastikan desain ownership dan borrowing dapat diterapkan dengan benar menggunakan kemampuan Zig.

Aktivitas:

- Mempelajari fitur tipe dan comptime Zig.
- Menguji desain "Owned(T)".
- Menguji desain "Borrowed(T)".
- Menguji ownership transfer.
- Menentukan allocator contract.
- Mempelajari pendekatan zust.
- Mempelajari analyzer CLR dan zbc.
- Menentukan batas runtime validation.

Deliverables:

- Architecture document.
- API prototype.
- Safety model.
- Technical limitations document.

Exit Criteria:

- API dasar dapat dikompilasi.
- Aturan ownership terdokumentasi.
- Keterbatasan pendekatan diketahui.
- Tidak ada klaim safety yang belum dapat dibuktikan.

Phase 1 — Core Ownership

Tujuan:

Membangun fondasi ownership.

Fitur:

- "Owned(T)".
- "Borrowed(T)".
- "BorrowedMut(T)".
- Ownership transfer.
- Basic runtime validation.
- Allocator integration.

Deliverables:

- Core library.
- Unit tests.
- Ownership examples.
- API documentation.

Exit Criteria:

- Basic ownership workflow berfungsi.
- Cleanup dapat diuji.
- Invalid handle dapat dideteksi sesuai batas implementasi.
- Tidak ada known critical bug pada test suite.

Phase 2 — Lifetime and Scope

Tujuan:

Menambahkan pengelolaan lifetime.

Fitur:

- Scope.
- Lifetime token.
- Borrow validation.
- Generation tracking.
- Pointer escape documentation.

Deliverables:

- Scope module.
- Lifetime module.
- Tests.
- Lifetime documentation.

Exit Criteria:

- Scope cleanup berfungsi.
- Borrow validation bekerja pada kasus yang didukung.
- Batas validitas handle terdokumentasi.

Phase 3 — Safe Containers

Tujuan:

Menyediakan container yang mengikuti safety model zsafe.

Fitur:

- SafeArray.
- SafeString.
- SafeBuffer.
- SafeList.
- SafeMap.

Deliverables:

- Container modules.
- Container tests.
- Examples.
- Performance benchmarks.

Exit Criteria:

- API container terdokumentasi.
- Bounds checking diuji.
- Ownership behavior diuji.
- Invalidation behavior dijelaskan.

Phase 4 — Resource Management

Tujuan:

Memperluas safety abstraction ke resource selain memori.

Fitur:

- Generic resource wrapper.
- Cleanup abstraction.
- Explicit transfer.
- Error-aware deinitialization.

Deliverables:

- Resource module.
- Examples.
- Tests.

Phase 5 — Static Analyzer MVP

Tujuan:

Mendeteksi beberapa kesalahan memory management secara statis.

Prioritas rule awal:

- Potential use-after-free.
- Potential double-free.
- Missing cleanup.
- Pointer escape.
- Suspicious ownership transfer.

Deliverables:

- CLI analyzer.
- Diagnostic format.
- Rule documentation.
- Regression tests.

Strategi implementasi:

Mulai dengan pendekatan yang paling dapat dipelihara. Evaluasi analisis source-level, Zig AIR, atau LLVM IR berdasarkan stabilitas toolchain, kemampuan deteksi, dan biaya pemeliharaan.

Jangan membuat ketergantungan pada internal compiler API sebelum manfaatnya jelas.

Phase 6 — Concurrency

Tujuan:

Menyediakan abstraction untuk shared memory.

Fitur:

- Shared ownership.
- Atomic reference counting.
- Mutex.
- RwLock.
- Concurrency tests.

Phase 7 — LSP and Ecosystem

Tujuan:

Membuat zsafe nyaman digunakan dalam workflow pengembangan.

Fitur:

- LSP.
- Editor diagnostics.
- CI integration.
- Analyzer configuration.
- Additional analysis rules.

---

15. MVP Scope

MVP harus fokus pada fitur inti, bukan seluruh visi produk.

15.1. Fitur Wajib

Fitur| Status MVP
Owned(T)| Wajib
Borrowed(T)| Wajib
BorrowedMut(T)| Wajib
Ownership transfer| Wajib
Allocator integration| Wajib
Basic runtime validation| Wajib
Scope management| Wajib
SafeArray(T)| Wajib
Unit tests| Wajib
Documentation| Wajib
Static analyzer| Belum wajib
LSP| Tidak termasuk
Concurrency abstraction| Tidak termasuk
SafeMap| Tidak termasuk
SafeList| Tidak termasuk

15.2. MVP Definition of Done

MVP dinyatakan selesai jika:

1. Core ownership API tersedia.
2. Borrowing API tersedia.
3. Ownership transfer dapat dilakukan secara eksplisit.
4. Scope cleanup bekerja.
5. SafeArray tersedia.
6. Allocator contract terdokumentasi.
7. Semua public API memiliki dokumentasi.
8. Test mencakup kasus normal dan invalid usage yang dapat diuji.
9. CI menjalankan test suite.
10. Safety limitations terdokumentasi.
11. Tidak ada klaim bahwa zsafe setara dengan Rust borrow checker.

---

16. Testing Strategy

16.1. Unit Testing

Setiap modul harus memiliki unit tests.

Contoh:

- Owned initialization.
- Owned deinitialization.
- Ownership transfer.
- Borrow creation.
- Mutable borrow behavior.
- Scope cleanup.
- SafeArray bounds.
- Allocator behavior.

16.2. Negative Testing

Pengujian harus mencakup kasus penggunaan yang tidak valid.

Contoh:

- Akses handle setelah deinit.
- Penggunaan borrow setelah scope berakhir.
- Ownership transfer yang tidak valid.
- Mutasi saat mutable borrow lain masih aktif.
- Cleanup berulang.

Pengujian harus menggunakan API yang aman untuk memicu error. Jangan menjadikan undefined behavior sebagai mekanisme pengujian.

16.3. Fuzz Testing

Fuzz testing dapat digunakan untuk:

- Container operations.
- Allocation patterns.
- Ownership state transitions.
- Analyzer input.
- Parser dan diagnostic handling.

16.4. Regression Testing

Setiap bug yang ditemukan harus memiliki regression test.

16.5. Performance Testing

Bandingkan:

- Raw Zig.
- Zig dengan runtime safety checks.
- zsafe dengan runtime validation.
- zsafe dengan konfigurasi validation yang berbeda.

Metrik:

- Execution time.
- Allocation count.
- Memory overhead.
- Binary size.
- Analyzer execution time.

Hasil benchmark harus menyebutkan konfigurasi build dan lingkungan pengujian.

---

17. Security Considerations

zsafe adalah proyek yang berhubungan langsung dengan keamanan memori.

Karena itu, proyek harus memiliki proses keamanan yang jelas.

17.1. Security Documentation

Dokumentasi wajib mencakup:

- Threat model.
- Safety guarantees.
- Known limitations.
- Unsafe boundary.
- FFI considerations.
- Concurrency considerations.

17.2. Vulnerability Reporting

Proyek harus menyediakan mekanisme pelaporan vulnerability.

Laporan perlu mencakup:

- Deskripsi masalah.
- Versi yang terdampak.
- Kondisi reproduksi.
- Dampak yang diketahui.
- Mitigasi jika tersedia.

17.3. Release Safety

Sebelum release:

- Jalankan seluruh test suite.
- Jalankan regression tests.
- Periksa perubahan public API.
- Periksa dokumentasi safety.
- Tinjau perubahan unsafe boundary.
- Pastikan benchmark tidak menyembunyikan overhead yang signifikan.

---

18. Documentation Requirements

Dokumentasi merupakan bagian penting dari zsafe.

Dokumentasi minimum:

Dokumen| Isi
README.md| Overview dan quick start
ownership.md| Ownership model
borrowing.md| Borrowing model
lifetime.md| Lifetime management
allocator.md| Allocator contract
safety-model.md| Tingkat dan jenis jaminan
unsafe-boundary.md| Operasi yang berada di luar jaminan
limitations.md| Batasan teknis
analyzer.md| Cara kerja analyzer
examples| Contoh penggunaan

Setiap public API harus menjelaskan:

1. Apa fungsi API?
2. Siapa pemilik data?
3. Siapa yang bertanggung jawab melakukan cleanup?
4. Apakah API mengalokasikan memori?
5. Apakah API mengembalikan pointer atau reference?
6. Berapa lama reference dapat digunakan?
7. Apa yang terjadi ketika object dipindahkan atau di-deinit?
8. Apa batasan keamanan API tersebut?

---

19. Success Metrics

Keberhasilan zsafe tidak hanya diukur dari jumlah fitur.

19.1. Library Metrics

- Jumlah public API yang memiliki test.
- Jumlah known critical bugs.
- Jumlah alokasi tambahan.
- Runtime overhead.
- Jumlah modul yang menggunakan zsafe.

19.2. Analyzer Metrics

- Jumlah rule yang tersedia.
- True positive rate pada test corpus.
- False positive rate pada test corpus.
- False negative pada test corpus yang diketahui.
- Waktu analisis.
- Stabilitas diagnostic.

19.3. Project Health Metrics

- Dokumentasi lengkap.
- CI stabil.
- Release reproducibility.
- Issue resolution time.
- Kontribusi komunitas.
- Kompatibilitas versi Zig.

Target numerik ditentukan setelah baseline MVP tersedia.

---

20. Risiko dan Mitigasi

Risiko| Dampak| Mitigasi
Tidak ada borrow checker di Zig| Tidak semua lifetime dapat dibuktikan secara statis| Kombinasikan tipe, runtime checks, dan analyzer
Raw pointer dapat melewati abstraction| Safety guarantee terbatas| Dokumentasikan unsafe boundary
Copying handle| Ownership dapat menjadi ambigu| Desain handle dan transfer secara eksplisit
Runtime overhead| Performa menurun| Benchmark dan optimisasi bertahap
Compiler API berubah| Analyzer dapat rusak| Isolasi compiler-specific integration
False positive analyzer| Developer kehilangan kepercayaan| Diagnostic confidence dan regression corpus
False negative analyzer| Bug tidak terdeteksi| Dokumentasikan cakupan dan batas analisis
API terlalu kompleks| Adopsi rendah| Mulai dari API minimal
Ketergantungan proyek lain| Risiko maintenance| Audit lisensi, kompatibilitas, dan aktivitas proyek
Klaim safety berlebihan| Pengguna memiliki ekspektasi keliru| Safety model dan dokumentasi yang ketat

---

21. Open Technical Questions

Pertanyaan berikut harus dijawab selama tahap desain.

Ownership

- Apakah "Owned(T)" menggunakan wrapper value atau pointer?
- Bagaimana mencegah copying handle yang menyebabkan double ownership?
- Apakah ownership transfer memerlukan state runtime?
- Bagaimana mendukung zero-sized types?
- Bagaimana menangani allocator yang berbeda?

Borrowing

- Bagaimana mutable borrowing direpresentasikan?
- Apakah runtime borrow counter diperlukan?
- Bagaimana menangani nested borrowing?
- Bagaimana mengelola reborrow?
- Bagaimana menangani pointer yang keluar dari borrow scope?

Lifetime

- Apakah scope menggunakan generation token?
- Bagaimana menangani nested scopes?
- Bagaimana menangani resource yang hidup lebih lama dari scope?
- Bagaimana menangani pointer escape?

Analyzer

- Apakah analyzer dimulai dari source-level parsing?
- Apakah Zig AIR merupakan pilihan yang layak?
- Apakah LLVM IR lebih sesuai untuk tahap berikutnya?
- Bagaimana mengelola perubahan versi compiler?
- Bagaimana mengurangi false positive?

Compatibility

- Versi Zig minimum yang didukung?
- Apakah zsafe harus mendukung beberapa versi Zig?
- Bagaimana strategi versioning?
- Apakah analyzer dan library memiliki release cycle yang sama?

Pertanyaan tersebut tidak boleh dijawab hanya berdasarkan asumsi. Setiap keputusan harus didukung prototype dan test.

---

22. Recommended Implementation Strategy

Strategi yang disarankan adalah mengembangkan zsafe dalam tiga lapisan.

Layer 1 — Safe Abstraction

Fokus pada library:

- Owned.
- Borrowed.
- BorrowedMut.
- Scope.
- SafeArray.
- Allocator management.

Tujuannya adalah memberikan API yang langsung bermanfaat bagi developer.

Layer 2 — Runtime Validation

Fokus pada:

- Owner state.
- Borrow state.
- Generation tracking.
- Lifetime validation.
- Resource cleanup.

Tujuannya adalah mendeteksi sebagian penggunaan handle yang tidak valid saat program berjalan.

Layer 3 — Static Analysis

Fokus pada:

- Ownership analysis.
- Lifetime analysis.
- Pointer escape.
- Cleanup analysis.
- Diagnostic reporting.

Tujuannya adalah mendeteksi masalah sebelum program dijalankan.

Ketiga lapisan ini harus memiliki dokumentasi dan klaim keamanan yang berbeda.

---

23. Final Product Vision

Visi akhir zsafe adalah menyediakan ekosistem memory-safety tooling untuk Zig.

Ekosistem tersebut terdiri dari:

zsafe
│
├── zsafe-lib
│   ├── Owned
│   ├── Borrowed
│   ├── BorrowedMut
│   ├── Scope
│   ├── SafeArray
│   ├── SafeString
│   ├── SafeMap
│   └── Resource
│
├── zsafe-analyzer
│   ├── Ownership analysis
│   ├── Lifetime analysis
│   ├── Pointer analysis
│   ├── Cleanup analysis
│   └── Diagnostics
│
└── zsafe-lsp
    ├── Editor diagnostics
    ├── Code navigation
    └── Analyzer integration

Target akhirnya bukan membuat Zig kehilangan karakteristik low-level-nya.

Sebaliknya, zsafe ingin membuat pengelolaan memori yang eksplisit menjadi lebih terstruktur, mudah diperiksa, dan lebih sulit disalahgunakan.

Prinsip utama zsafe:

«Make memory ownership explicit, make lifetime visible, and make unsafe operations auditable.»

zsafe harus mengutamakan keamanan yang dapat diuji dan dibuktikan daripada klaim keamanan yang terlalu luas.