# Aturan R8 untuk build release.

# WorkManager (ditarik plugin) memakai Room; Room membuat *_Impl lewat refleksi,
# tanpa ini R8 membuang konstruktornya -> crash "Failed to create an instance of
# class androidx.work.impl.WorkDatabase" saat aplikasi dibuka.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keepnames class androidx.work.impl.WorkDatabase

# flutter_local_notifications menyimpan jadwal pengingat dengan Gson (TypeToken generik).
# Tanpa ini: "TypeToken must be created with a type argument" -> pengingat H-2 gagal dijadwalkan.
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.dexterous.** { *; }
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken

# TensorFlow Lite (ultralytics_yolo) memanggil kelas Java dari kode native (JNI).
-keep class org.tensorflow.** { *; }
-dontwarn org.tensorflow.**
