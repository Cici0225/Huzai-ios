plugins { kotlin("multiplatform") version "2.2.20" }
kotlin {
    iosArm64 { binaries.framework { baseName = "HuzaiShared"; isStatic = true } }
    iosSimulatorArm64 { binaries.framework { baseName = "HuzaiShared"; isStatic = true } }
    jvm()
    sourceSets { commonMain.dependencies { } }
}
