cmake_minimum_required(VERSION 3.21)
project(gramgram_tgcalls LANGUAGES C CXX OBJC OBJCXX)

# Builds the tgcalls VoIP library for macOS exactly like tdesktop's lib_tgcalls.cmake (minus Qt-only platform
# glue). Inputs: -DTGCALLS_ROOT=<tgcalls checkout> -DCMAKE_PREFIX_PATH=<tg_owt install>

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

find_package(tg_owt REQUIRED)

set(BREW_PREFIX "/opt/homebrew" CACHE PATH "Homebrew prefix")
set(OPENSSL_ROOT_DIR "${BREW_PREFIX}/opt/openssl@3")
find_package(OpenSSL REQUIRED)

set(TG "${TGCALLS_ROOT}/tgcalls")

# Apple platform glue: the exact tdesktop list (iOS-only files such as CustomExternalCapturer are excluded).
set(DARWIN_SOURCES
    ${TG}/platform/darwin/CustomSimulcastEncoderAdapter.cpp
    ${TG}/platform/darwin/DarwinFFMpeg.mm
    ${TG}/platform/darwin/DarwinInterface.mm
    ${TG}/platform/darwin/DarwinVideoSource.mm
    ${TG}/platform/darwin/DesktopSharingCapturer.mm
    ${TG}/platform/darwin/ExtractCVPixelBuffer.mm
    ${TG}/platform/darwin/h265_nalu_rewriter.cc
    ${TG}/platform/darwin/objc_video_encoder_factory.mm
    ${TG}/platform/darwin/objc_video_decoder_factory.mm
    ${TG}/platform/darwin/RTCCodecSpecificInfoH265.mm
    ${TG}/platform/darwin/RTCH265ProfileLevelId.mm
    ${TG}/platform/darwin/TGCMIOCapturer.m
    ${TG}/platform/darwin/TGCMIODevice.mm
    ${TG}/platform/darwin/TGRTCCVPixelBuffer.mm
    ${TG}/platform/darwin/TGRTCDefaultVideoDecoderFactory.mm
    ${TG}/platform/darwin/TGRTCDefaultVideoEncoderFactory.mm
    ${TG}/platform/darwin/TGRTCVideoDecoderH264.mm
    ${TG}/platform/darwin/TGRTCVideoDecoderH265.mm
    ${TG}/platform/darwin/TGRTCVideoEncoderH264.mm
    ${TG}/platform/darwin/TGRTCVideoEncoderH265.mm
    ${TG}/platform/darwin/VideoCameraCapturerMac.mm
    ${TG}/platform/darwin/VideoCapturerInterfaceImpl.mm
    ${TG}/platform/darwin/VideoCMIOCapture.mm
)

# Group calls (needs rnnoise) are left out of this 1:1 voice build.
file(GLOB TGCALLS_SOURCES CONFIGURE_DEPENDS
    ${TG}/*.cpp
    ${TG}/utils/*.cpp
    ${TG}/v2/*.cpp
    ${TG}/desktop_capturer/*.cpp
    ${TG}/third-party/*.cpp
    ${DARWIN_SOURCES}
)

# Same exclusions as tdesktop on Apple (Qt renders video; those capturers/views are tdesktop-specific).

add_library(tgcalls STATIC ${TGCALLS_SOURCES})

target_include_directories(tgcalls
    PUBLIC ${TGCALLS_ROOT}
    PRIVATE ${TG}
    PRIVATE ${BREW_PREFIX}/opt/ffmpeg@8/include
    PRIVATE ${BREW_PREFIX}/opt/opus/include
)

target_compile_definitions(tgcalls
    PUBLIC TGCALLS_USE_STD_OPTIONAL
    PRIVATE WEBRTC_APP_TDESKTOP RTC_ENABLE_H265 RTC_ENABLE_VP9
)

target_compile_options(tgcalls PRIVATE
    -fobjc-arc
    -Wno-deprecated-volatile -Wno-ambiguous-reversed-operator -Wno-deprecated-declarations
    -Wno-unqualified-std-cast-call -Wno-unused-function -Wno-deprecated-builtins
)

target_link_libraries(tgcalls PUBLIC tg_owt::tg_owt OpenSSL::Crypto OpenSSL::SSL)

install(TARGETS tgcalls ARCHIVE DESTINATION lib)
