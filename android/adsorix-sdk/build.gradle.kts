plugins {
    id("com.android.library")
    `maven-publish`
}

android {
    namespace = "com.adsorix.sdk"
    compileSdk = 35

    defaultConfig {
        minSdk = 21
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        consumerProguardFiles("consumer-rules.pro")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }

    publishing {
        singleVariant("release") {
            withSourcesJar()
        }
    }
}

// `./gradlew :adsorix-sdk:publishToMavenLocal` puts the library in the local Maven cache of this machine. With `GITHUB_ACTOR` and
// `GITHUB_TOKEN` set (a GitHub Actions job, or your own token), `publish` uploads it to GitHub Packages (com.adsorix:adsorix-sdk).
afterEvaluate {
    publishing {
        publications {
            register<MavenPublication>("release") {
                from(components["release"])
                groupId = "com.adsorix"
                artifactId = "adsorix-sdk"
                version = "0.2.0"
            }
        }
        // Only when GitHub credentials are present: the Maven registry of this repository on GitHub Packages.
        val actor = System.getenv("GITHUB_ACTOR")
        val token = System.getenv("GITHUB_TOKEN")
        if (actor != null && token != null) {
            repositories {
                maven {
                    name = "GitHubPackages"
                    url = uri("https://maven.pkg.github.com/hostpika/Adsorix-SDK")
                    credentials {
                        username = actor
                        password = token
                    }
                }
            }
        }
    }
}

dependencies {
    implementation("androidx.annotation:annotation:1.9.1")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")

    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test:core:1.6.1")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
}
