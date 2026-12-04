// Qualification probe for the pinned CrispEmbed runtime. Use headers from
// the same CrispEmbed revision as the library. See the Mail cache roadmap.
#include "ppocrv6_det.h"
#include "ppocrv6_ocr.h"
#include "ocr_crop.h"

#include <algorithm>
#include <chrono>
#include <fstream>
#include <iostream>
#include <memory>
#include <string>
#include <vector>

int main(int argc, char **argv) {
    if (argc != 4) {
        std::cerr << "usage: ppocrv6-probe detector.gguf recognizer.gguf aligned.ppm\n";
        return 64;
    }
    std::ifstream input(argv[3], std::ios::binary);
    std::string magic;
    int w = 0, h = 0, max = 0;
    input >> magic >> w >> h >> max;
    input.get();
    if (magic != "P6" || w < 32 || h < 32 || w > 1024 || h > 1024 ||
        w % 32 != 0 || h % 32 != 0 || max != 255) {
        std::cerr << "expected an 8-bit P6 image with 32-pixel-aligned dimensions\n";
        return 65;
    }
    std::vector<uint8_t> rgb(w * h * 3);
    if (!input.read(reinterpret_cast<char *>(rgb.data()), rgb.size())) return 65;
    using clock = std::chrono::steady_clock;
    const auto start = clock::now();
    std::unique_ptr<ppocrv6_det::context, decltype(&ppocrv6_det::free)>
        detector(ppocrv6_det::init(argv[1], 2), ppocrv6_det::free);
    std::unique_ptr<ppocrv6_ocr_context, decltype(&ppocrv6_ocr_free)>
        recognizer(ppocrv6_ocr_init(argv[2], 2), ppocrv6_ocr_free);
    if (!detector || !recognizer) return 66;
    const auto loaded = clock::now();
    for (int repeat = 0; repeat < 2; ++repeat) {
        const auto began = clock::now();
        auto boxes = ppocrv6_det::detect_raw(detector.get(), rgb.data(), w, h, 3, 0.3f);
        std::sort(boxes.begin(), boxes.end(), [](const auto &a, const auto &b) { return a.y < b.y; });
        std::string recognized;
        for (const auto &box : boxes) {
            int cw = 0, ch = 0, length = 0;
            auto crop = ocr_crop::extract_quad(rgb.data(), w, h, 3, box.qx, box.qy, 2, &cw, &ch);
            if (crop.empty()) continue;
            const auto *text = ppocrv6_ocr_recognize_raw(recognizer.get(), crop.data(), cw, ch, 3, &length);
            if (text && length > 0) recognized += std::string(text, length) + "\n";
        }
        const auto elapsed = std::chrono::duration<double>(clock::now() - began).count();
        std::cout << "pass " << repeat + 1 << " " << elapsed << "s, " << boxes.size() << " regions\n"
                  << recognized << std::flush;
        if (recognized.find("Invoice Aurora 7421") == std::string::npos ||
            recognized.find("Überweisung am 2. Dezember") == std::string::npos) return 2;
    }
    std::cout << "model load " << std::chrono::duration<double>(loaded - start).count() << "s\n";
}
