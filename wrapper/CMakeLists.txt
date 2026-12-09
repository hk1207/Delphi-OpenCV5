cmake_minimum_required(VERSION 3.16)
project(opencv_delphi_wrapper CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Поиск OpenCV. Пользователь должен будет указать OpenCV_DIR при конфигурировании, 
# если OpenCV установлен не в стандартных путях.
find_package(OpenCV 5 REQUIRED CONFIG)

include_directories(${OpenCV_INCLUDE_DIRS})

add_library(opencv_delphi_wrapper SHARED
    core.cpp
    imgcodecs.cpp
    highgui.cpp
    imgproc.cpp
    videoio.cpp
    video.cpp
    objdetect.cpp
    calib3d.cpp
    features2d.cpp
    dnn.cpp
    ml.cpp
    tracking.cpp
    stereo.cpp
    photo.cpp
    stitching.cpp
    persistence.cpp
    core_ops.cpp
    core_diag.cpp
    ptcloud.cpp
    helpers.cpp
    dnn_models.cpp
    yolo_postprocess.cpp
)

target_link_libraries(opencv_delphi_wrapper
    ${OpenCV_LIBS}
)

if(MSVC)
    target_compile_options(opencv_delphi_wrapper PRIVATE /EHa)
endif()

# List the DLLs from the selected SDK so the Delphi build can stage them.
set(opencv_runtime_files)
foreach(opencv_lib IN LISTS OpenCV_LIBS)
    if(TARGET ${opencv_lib})
        get_target_property(opencv_lib_type ${opencv_lib} TYPE)
        if(opencv_lib_type STREQUAL "SHARED_LIBRARY")
            list(APPEND opencv_runtime_files "$<TARGET_FILE:${opencv_lib}>")
        endif()
    endif()
endforeach()
list(REMOVE_DUPLICATES opencv_runtime_files)
file(GENERATE OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/opencv-runtime-$<CONFIG>.txt"
    CONTENT "$<JOIN:${opencv_runtime_files},\n>\n")
