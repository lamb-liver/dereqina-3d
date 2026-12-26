#include "pack.hpp"
#include "crypto.hpp"
#include "json.hpp"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <map>
#include <set>
#include <sstream>
#include <utility>

#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#define STBI_NO_FAILURE_STRINGS
#include "stb_image.h"

static bool readFile(const std::string& path, std::vector<uint8_t>& out, size_t limit) {
    std::ifstream f(std::filesystem::u8path(path), std::ios::binary);
    if (!f) return false;
    f.seekg(0, std::ios::end);
    auto n = f.tellg();
    if (n <= 0 || size_t(n) > limit) return false;
    f.seekg(0);
    out.resize(size_t(n));
    f.read(reinterpret_cast<char*>(out.data()), n);
    return bool(f);
}

static std::string joinPath(const std::string& a, const std::string& b) {
    if (a.empty()) return b;
    char sep = '/';
#ifdef _WIN32
    sep = '\\';
#endif
    if (a.back() == '/' || a.back() == '\\') return a + b;
    return a + sep + b;
}

static bool safeRel(const std::string& rel) {
    if (rel.empty() || rel[0] == '/' || rel[0] == '\\' || rel.find('\0') != std::string::npos) return false;
    std::string cur;
    for (size_t i = 0; i <= rel.size(); i++) {
        if (i == rel.size() || rel[i] == '/' || rel[i] == '\\') {
            if (cur == "..") return false;
            cur.clear();
        } else cur.push_back(rel[i]);
    }
    return true;
}

static bool inflateRaw(const std::vector<uint8_t>& in, std::vector<uint8_t>& out, size_t expect) {
    out.resize(expect);
    int len = stbi_zlib_decode_noheader_buffer(reinterpret_cast<char*>(out.data()), int(expect),
                                               reinterpret_cast<const char*>(in.data()), int(in.size()));
    return len >= 0 && size_t(len) == expect;
}

static bool pngHeaderOk(const std::vector<uint8_t>& b, int w, int h) {
    static const uint8_t sig[8] = {137, 80, 78, 71, 13, 10, 26, 10};
    static const uint8_t iend[12] = {0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130};
    if (b.size() < 24) return false;
    if (!std::equal(sig, sig + 8, b.begin())) return false;
    if (!std::equal(iend, iend + 12, b.end() - 12)) return false;
    int pw = (b[16] << 24) | (b[17] << 16) | (b[18] << 8) | b[19];
    int ph = (b[20] << 24) | (b[21] << 16) | (b[22] << 8) | b[23];
    return pw == w && ph == h;
}

static bool decodePng(const std::vector<uint8_t>& bytes, RgbaImage& img) {
    int w = 0, h = 0, n = 0;
    unsigned char* p = stbi_load_from_memory(bytes.data(), int(bytes.size()), &w, &h, &n, 4);
    if (!p) return false;
    img.w = w; img.h = h;
    img.px.assign(p, p + w * h * 4);
    stbi_image_free(p);
    return true;
}

bool LoadedClip::opaque(int frame, double normX, double normYFromBottom, bool flippedX, uint8_t threshold) const {
    return alpha(frame, flippedX ? 1.0 - normX : normX, normYFromBottom, false) * 255.0 > threshold;
}

double LoadedClip::alpha(int frame, double x, double yFromBottom, bool flipped) const {
    if (images.empty() || mask.empty()) return 0;
    int f = std::max(0, std::min(spec.frames - 1, frame));
    double mx = flipped ? 1.0 - x : x;
    int col = std::max(0, std::min(spec.maskWidth - 1, int(mx * spec.maskWidth)));
    int row = std::max(0, std::min(spec.maskHeight - 1, spec.maskHeight - 1 - int(yFromBottom * spec.maskHeight)));
    size_t offset = size_t(f * spec.maskHeight + row) * spec.maskWidth + col;
    if (offset >= mask.size()) return 0;
    return mask[offset] / 255.0;
}

static PackClipSpec parseClip(const Json& j) {
    PackClipSpec s;
    s.id = j.str("id");
    s.file = j.str("file");
    s.frames = j.integer("frames");
    s.fps = j.num("fps", 15);
    s.loop = j.flag("loop");
    s.seated = j.flag("seated");
    s.angle = j.num("angle");
    s.width = j.integer("width");
    s.height = j.integer("height");
    s.maskWidth = j.integer("maskWidth");
    s.maskHeight = j.integer("maskHeight");
    s.maskFile = j.str("maskFile");
    if (auto* ff = j.get("frameFiles"); ff && ff->type == Json::ARR)
        for (auto& x : ff->a) if (x.type == Json::STR) s.frameFiles.push_back(x.s);
    return s;
}

static bool parseManifest(const std::string& text, PackManifest& m, std::string& err) {
    try {
        Json j = parseJson(text);
        m.schema = j.str("schema");
        m.label = j.str("label");
        m.physicsMode = j.str("physicsMode");
        m.fps = j.num("fps");
        m.canonicalPt = j.integer("canonicalPt");
        m.frameWidth = j.integer("frameWidth");
        m.frameHeight = j.integer("frameHeight");
        m.maskWidth = j.integer("maskWidth");
        m.maskHeight = j.integer("maskHeight");
        m.alphaThreshold = uint8_t(j.integer("alphaThreshold"));
        m.footYFrac = j.num("footYFrac");
        m.seatYFrac = j.num("seatYFrac");
        m.sitXFrac = j.num("sitXFrac");
        if (auto* sz = j.get("sizesPt"); sz && sz->type == Json::ARR)
            for (auto& v : sz->a) m.sizesPt.push_back(v.asInt());
        if (auto* clips = j.get("clips"); clips && clips->type == Json::ARR)
            for (auto& c : clips->a) m.clips.push_back(parseClip(c));
        return true;
    } catch (...) {
        err = "manifest.json 格式、版本、尺寸、錨點或播放速率有誤";
        return false;
    }
}

struct Budget {
    long long remaining = 192LL * 1024 * 1024;
    long long pixels = 0;
    bool reserve(long long bytes, long long px) {
        if (bytes > remaining || pixels + px > 300000000) return false;
        remaining -= bytes;
        pixels += px;
        return true;
    }
};

static bool validateClip(const std::string& root, const PackClipSpec& s, const PackManifest& m, Budget& budget,
                         PetPack::Snapshot& snap, std::string& err) {
    if (s.frames < 1 || s.frames > 600 || int(s.frameFiles.size()) != s.frames || s.fps < 1 || s.fps > 120 ||
        s.width != m.frameWidth || s.height != m.frameHeight || s.maskWidth != m.maskWidth || s.maskHeight != m.maskHeight) {
        err = "影格數、尺寸或播放速率有誤 · " + s.id;
        return false;
    }
    long long px = 1LL * s.width * s.height * s.frames;
    long long mx = 1LL * s.maskWidth * s.maskHeight * s.frames;
    if (!budget.reserve(0, px) || px > 48000000 || mx > 16000000) {
        err = "片段超出解碼上限 · " + s.id;
        return false;
    }
    if (!safeRel(s.maskFile)) { err = "路徑不合法 · " + s.maskFile; return false; }
    std::vector<uint8_t> compressed;
    if (!readFile(joinPath(root, s.maskFile), compressed, 20000000) || !budget.reserve(compressed.size(), 0)) {
        err = "缺少檔案、無法讀取或超出容量 · " + s.maskFile;
        return false;
    }
    std::vector<uint8_t> mask;
    if (!inflateRaw(compressed, mask, size_t(s.frames) * s.maskWidth * s.maskHeight)) {
        err = "遮罩損壞或長度不符 · " + s.maskFile;
        return false;
    }
    snap.spec = s;
    snap.compressedMask = compressed;
    snap.frames.resize(s.frames);
    for (int i = 0; i < s.frames; i++) {
        const std::string& rel = s.frameFiles[i];
        if (!safeRel(rel)) { err = "路徑不合法 · " + rel; return false; }
        if (!readFile(joinPath(root, rel), snap.frames[i], 8000000) || !budget.reserve(snap.frames[i].size(), 0)) {
            err = "缺少檔案、無法讀取或超出容量 · " + rel;
            return false;
        }
        if (!pngHeaderOk(snap.frames[i], s.width, s.height)) {
            err = "PNG 損壞或尺寸不符 · " + rel;
            return false;
        }
        size_t start = size_t(i) * s.maskWidth * s.maskHeight;
        bool any = false;
        for (int k = 0; k < s.maskWidth * s.maskHeight; k++)
            if (mask[start + k] > m.alphaThreshold) { any = true; break; }
        if (!any) { err = "遮罩全透明 · " + s.id + " 第 " + std::to_string(i) + " 格"; return false; }
        if (s.id == "stretch") {
            bool crop = false;
            for (int x = 0; x < s.maskWidth; x++)
                if (mask[start + x] > m.alphaThreshold) crop = true;
            RgbaImage img;
            if (!decodePng(snap.frames[i], img) || img.w != s.width || img.h != s.height) {
                err = "PNG 損壞或尺寸不符 · " + rel;
                return false;
            }
            for (int x = 0; x < img.w; x++)
                if (img.px[(0 * img.w + x) * 4 + 3] > m.alphaThreshold) crop = true;
            if (crop) snap.cropped.push_back(i);
        }
    }
    return true;
}

void PetPack::adopt(PetPack& other) {
    std::lock_guard<std::mutex> lock(mu);
    std::lock_guard<std::mutex> otherLock(other.mu);
    rootURL = std::move(other.rootURL);
    extrasURL = std::move(other.extrasURL);
    manifest = std::move(other.manifest);
    characterId = std::move(other.characterId);
    characterName = std::move(other.characterName);
    characterVersion = std::move(other.characterVersion);
    hitZones = other.hitZones;
    characterZones = std::move(other.characterZones);
    packDialogue = std::move(other.packDialogue);
    dialogueWarning = std::move(other.dialogueWarning);
    hasPoses = other.hasPoses;
    externalGrab = other.externalGrab;
    error = std::move(other.error);
    croppedFrames = std::move(other.croppedFrames);
    snapshots = std::move(other.snapshots);
    cache = std::move(other.cache);
    lruOrder = std::move(other.lruOrder);
    pinned = std::move(other.pinned);
    failed = std::move(other.failed);
}

bool PetPack::load(const std::string& packDir, const std::string& extrasDir) {
    error.clear();
    snapshots.clear();
    cache.clear();
    lruOrder.clear();
    failed.clear();
    hasPoses = false;
    externalGrab = false;
    characterId = "dereqina";
    characterName = "德蕾琪娜";
    characterVersion.clear();
    hitZones = {};
    characterZones.clear();
    packDialogue.clear();
    croppedFrames.clear();
    rootURL = packDir;
    extrasURL = extrasDir;
    std::error_code ec;
    if (!std::filesystem::is_directory(std::filesystem::u8path(packDir), ec)) {
        error = "找不到影格包資料夾";
        return false;
    }
    std::vector<uint8_t> manBytes;
    if (!readFile(joinPath(packDir, "manifest.json"), manBytes, 2000000)) {
        error = "缺少檔案、無法讀取或超出容量 · manifest.json";
        return false;
    }
    std::string text(manBytes.begin(), manBytes.end());
    if (!parseManifest(text, manifest, error)) return false;
    {
        std::vector<uint8_t> characterBytes;
        if (readFile(joinPath(packDir, "character.json"), characterBytes, 20000)) {
            try {
                Json j = parseJson(std::string(characterBytes.begin(), characterBytes.end()));
                std::string id = j.str("id");
                if (!id.empty()) characterId = id;
                std::string name = j.str("name");
                if (name.empty()) name = j.str("label");
                if (!name.empty()) characterName = name;
                else if (characterId != "dereqina") characterName = characterId;
                characterVersion = j.str("version");
                if (auto* z = j.get("hitZones"); z && z->type == Json::OBJ) {
                    auto take = [&](const char* key, double fallback) {
                        double v = z->num(key, fallback);
                        return (v > 0.05 && v < 0.95) ? v : fallback;
                    };
                    hitZones.standHeadY = take("standHeadY", hitZones.standHeadY);
                    hitZones.seatHeadY = take("seatHeadY", hitZones.seatHeadY);
                    hitZones.standShoeY = take("standShoeY", hitZones.standShoeY);
                    hitZones.seatShoeY = take("seatShoeY", hitZones.seatShoeY);
                    hitZones.shoulderY = take("shoulderY", hitZones.shoulderY);
                    hitZones.shoulderX = take("shoulderX", hitZones.shoulderX);
                    // Missing beret keys keep the old head band. Both keys must be valid.
                    if (z->get("standBeretY") && z->get("seatBeretY")) {
                        hitZones.standBeretY = take("standBeretY", 0);
                        hitZones.seatBeretY = take("seatBeretY", 0);
                        if (!hitZones.hasBeret()) {
                            hitZones.standBeretY = 0;
                            hitZones.seatBeretY = 0;
                        }
                    }
                }
                if (auto* zones = j.get("zones"); zones && zones->type == Json::ARR) {
                    for (auto& item : zones->a) {
                        if (item.type != Json::OBJ) continue;
                        CharacterZone zone;
                        zone.name = item.str("name");
                        if (zone.name.empty()) continue;
                        auto bound = [&](const char* key, double fallback) {
                            double v = item.num(key, fallback);
                            return (v >= 0 && v <= 1) ? v : fallback;
                        };
                        zone.standMinY = bound("standMinY", item.num("standY", 0));
                        zone.standMaxY = bound("standMaxY", 1);
                        zone.seatMinY = bound("seatMinY", item.num("seatY", 0));
                        zone.seatMaxY = bound("seatMaxY", 1);
                        zone.minX = bound("minX", 0);
                        zone.maxX = bound("maxX", 1);
                        zone.action = item.str("action", "click");
                        zone.dialogue = item.str("dialogue", zone.name);
                        if (zone.standMinY > zone.standMaxY) std::swap(zone.standMinY, zone.standMaxY);
                        if (zone.seatMinY > zone.seatMaxY) std::swap(zone.seatMinY, zone.seatMaxY);
                        characterZones.push_back(zone);
                    }
                    auto applyNamed = [&](const char* name, auto setter) {
                        for (auto& zone : characterZones) if (zone.name == name) setter(zone);
                    };
                    applyNamed("head", [&](const CharacterZone& zone) {
                        hitZones.standHeadY = zone.standMinY;
                        hitZones.seatHeadY = zone.seatMinY;
                    });
                    applyNamed("beret", [&](const CharacterZone& zone) {
                        hitZones.standBeretY = zone.standMinY;
                        hitZones.seatBeretY = zone.seatMinY;
                    });
                    applyNamed("leftShoe", [&](const CharacterZone& zone) {
                        hitZones.standShoeY = zone.standMaxY;
                        hitZones.seatShoeY = zone.seatMaxY;
                    });
                    applyNamed("shoulder", [&](const CharacterZone& zone) {
                        hitZones.shoulderY = zone.standMinY;
                    });
                }
            } catch (...) {
                // Missing or damaged character data keeps the built-in zones.
                characterZones.clear();
            }
        }
    }
    {
        std::vector<uint8_t> dialogueBytes;
        dialogueWarning.clear();
        auto file = joinPath(packDir, "dialogue.json");
        std::error_code ec;
        auto status = std::filesystem::symlink_status(std::filesystem::u8path(file), ec);
        if (std::filesystem::exists(status)) dialogueWarning = "dialogue.json 無法讀取或沒有有效台詞";
        if (std::filesystem::is_regular_file(status) && readFile(file, dialogueBytes, 65536)) {
            try {
                Json j = parseJson(std::string(dialogueBytes.begin(), dialogueBytes.end()));
                std::string rows;
                auto append = [&](const std::string& event, const std::string& period, const std::string& text) {
                    if (event.empty() || text.empty() || text.size() > 96) return;
                    if (period != "*" && period != "morning" && period != "day" && period != "evening" && period != "night") return;
                    for (unsigned char c : text) if (c < 32 || c == 127) return;
                    rows += event + "|" + period + "|" + text + "\n";
                };
                auto takeLines = [&](const Json& node) {
                    if (node.type == Json::ARR) {
                        for (auto& item : node.a) {
                            if (item.type == Json::STR) append("general", "*", item.s);
                            else if (item.type == Json::OBJ)
                                append(item.str("event", "general"), item.str("period", "*"), item.str("text"));
                        }
                    }
                };
                if (j.type == Json::ARR) takeLines(j);
                else if (j.type == Json::OBJ) {
                    if (auto* lines = j.get("lines")) takeLines(*lines);
                    for (auto& kv : j.o) {
                        if (kv.first == "lines") continue;
                        if (kv.second.type == Json::ARR) {
                            for (auto& item : kv.second.a) {
                                if (item.type == Json::STR) append(kv.first, "*", item.s);
                                else if (item.type == Json::OBJ)
                                    append(kv.first, item.str("period", "*"), item.str("text", item.s));
                            }
                        }
                    }
                }
                packDialogue = rows;
                if (!rows.empty()) dialogueWarning.clear();
            } catch (...) {
                packDialogue.clear();
            }
        }
    }
    if (manifest.schema != "dereqina-3d-pack-v1" || manifest.fps < 1 || manifest.fps > 120 ||
        manifest.frameWidth < 1 || manifest.frameWidth > 2048 || manifest.frameHeight < 1 || manifest.frameHeight > 2048 ||
        manifest.maskWidth < 1 || manifest.maskWidth > manifest.frameWidth ||
        manifest.maskHeight < 1 || manifest.maskHeight > manifest.frameHeight ||
        manifest.footYFrac < 0 || manifest.footYFrac > 1 || manifest.seatYFrac < 0 || manifest.seatYFrac > 0.88 ||
        manifest.sitXFrac < 0 || manifest.sitXFrac > 1 || manifest.alphaThreshold >= 255 || manifest.clips.size() > 64) {
        error = "manifest.json 格式、版本、尺寸、錨點或播放速率有誤";
        return false;
    }
    std::set<std::string> ids;
    for (auto& s : manifest.clips) {
        if (s.id.empty() || !ids.insert(s.id).second) { error = "片段名稱重複或空白 · " + s.id; return false; }
        if ((s.id == "sit" || s.id == "rise" || s.id == "start" || s.id == "stop") && s.loop) {
            error = "過渡片段不可循環 · " + s.id;
            return false;
        }
    }
    const char* required[] = {"idle", "walk", "start", "stop", "sit", "perch", "rise", "greeting", "tuck", "drowsy", "look", "stretch"};
    std::string missing;
    for (auto* id : required) if (!ids.count(id)) { if (!missing.empty()) missing += "、"; missing += id; }
    if (!missing.empty()) { error = "缺少片段 · " + missing; return false; }

    Budget budget;
    budget.reserve(manBytes.size(), 0);
    for (auto& spec : manifest.clips) {
        Snapshot snap;
        if (!validateClip(packDir, spec, manifest, budget, snap, error)) return false;
        snapshots[spec.id] = std::move(snap);
    }

    std::string key = sha256Hex(manBytes);
    if (key == "1a90fe627dd028e0fa062be83a3400f8ae04bcd5c8799b110595fa13c58dd16b" && !extrasDir.empty()) {
        std::vector<uint8_t> extraBytes;
        if (!readFile(joinPath(extrasDir, "manifest.json"), extraBytes, 200000)) {
            error = "缺少互動動作";
            return false;
        }
        PackManifest extra;
        std::string extraText(extraBytes.begin(), extraBytes.end());
        if (!parseManifest(extraText, extra, error)) return false;
        std::map<std::string, int> counts = {
            {"gaze", 90}, {"wriggle", 24}, {"nuzzle", 32}, {"breath", 90},
            {"start", 24}, {"stop", 18}, {"rightstart", 24}, {"rightwalk", 18},
            {"rightstop", 18}, {"settle", 9}, {"flight", 18},
            {"swing", 75}, {"seatpat", 24}, {"boot", 30}, {"leftboot", 30}, {"wind", 240},
            {"stretch", 69}, {"greeting", 60}};
        // New idle clips stay optional so an older Extras folder still loads.
        std::map<std::string, int> optional = {{"tilt", 36}, {"seattilt", 36}, {"twirl", 48}};
        std::set<std::string> extraIds;
        for (auto& spec : extra.clips) extraIds.insert(spec.id);
        if (extraIds.size() != extra.clips.size()) { error = "缺少互動動作"; return false; }
        for (auto& kv : counts) if (!extraIds.count(kv.first)) { error = "缺少互動動作"; return false; }
        Budget extraBudget;
        extraBudget.reserve(extraBytes.size(), 0);
        for (auto& spec : extra.clips) {
            auto need = counts.find(spec.id);
            if (need == counts.end()) continue;
            if (spec.frames != need->second) { error = "互動影格數錯誤"; return false; }
            Snapshot snap;
            if (!validateClip(extrasDir, spec, manifest, extraBudget, snap, error)) return false;
            snapshots[spec.id] = std::move(snap);
        }
        for (auto& spec : extra.clips) {
            auto need = optional.find(spec.id);
            if (need == optional.end() || spec.frames != need->second) continue;
            Snapshot snap;
            std::string skip;
            if (!validateClip(extrasDir, spec, manifest, extraBudget, snap, skip)) continue;
            snapshots[spec.id] = std::move(snap);
        }
        hasPoses = true;
        error.clear();
    }

    if (!hasPoses) {
        std::string localExtras = joinPath(packDir, "Extras");
        bool extraDir = std::filesystem::is_directory(std::filesystem::u8path(localExtras), ec);
        std::vector<uint8_t> extraBytes;
        if (extraDir && readFile(joinPath(localExtras, "manifest.json"), extraBytes, 200000)) {
            PackManifest extra;
            std::string extraErr;
            std::string extraText(extraBytes.begin(), extraBytes.end());
            if (parseManifest(extraText, extra, extraErr) && extra.clips.size() <= 64) {
                Budget extraBudget;
                extraBudget.reserve(extraBytes.size(), 0);
                bool extraOk = true;
                std::map<std::string, Snapshot> extraSnaps;
                for (auto& spec : extra.clips) {
                    if (spec.id.empty() || snapshots.count(spec.id)) continue;
                    Snapshot snap;
                    if (!validateClip(localExtras, spec, manifest, extraBudget, snap, extraErr)) { extraOk = false; break; }
                    extraSnaps[spec.id] = std::move(snap);
                }
                if (extraOk) {
                    for (auto& kv : extraSnaps) snapshots[kv.first] = std::move(kv.second);
                    if (!extraSnaps.empty()) {
                        externalGrab = snapshots.count("wriggle") != 0;
                        hasPoses = externalGrab || snapshots.count("nuzzle");
                    }
                }
            }
        }
    }

    croppedFrames = snapshots["stretch"].cropped;
    LoadedClip idle;
    if (!decodeInto("idle", idle)) { error = "無法解碼 idle"; return false; }
    cache["idle"] = std::move(idle);
    lruOrder = {"idle"};
    return true;
}

bool PetPack::decodeInto(const std::string& id, LoadedClip& out) {
    auto it = snapshots.find(id);
    if (it == snapshots.end()) return false;
    const Snapshot& snap = it->second;
    out.spec = snap.spec;
    if (!inflateRaw(snap.compressedMask, out.mask, size_t(snap.spec.frames) * snap.spec.maskWidth * snap.spec.maskHeight))
        return false;
    out.images.resize(snap.frames.size());
    for (size_t i = 0; i < snap.frames.size(); i++) {
        if (!decodePng(snap.frames[i], out.images[i])) return false;
        if (out.images[i].w != snap.spec.width || out.images[i].h != snap.spec.height) return false;
    }
    return true;
}

void PetPack::touchLocked(const std::string& id) {
    lruOrder.erase(std::remove(lruOrder.begin(), lruOrder.end(), id), lruOrder.end());
    lruOrder.push_back(id);
}

void PetPack::evictLocked() {
    while (int(cache.size()) > maxCachedClips) {
        auto it = std::find_if(lruOrder.begin(), lruOrder.end(), [&](const std::string& id) {
            return std::find(pinned.begin(), pinned.end(), id) == pinned.end();
        });
        if (it == lruOrder.end()) break;
        cache.erase(*it);
        lruOrder.erase(it);
    }
}

LoadedClip& PetPack::clip(const std::string& id) {
    std::lock_guard<std::mutex> lock(mu);
    auto hit = cache.find(id);
    if (hit != cache.end()) {
        if (lruOrder.empty() || lruOrder.back() != id) touchLocked(id);
        return hit->second;
    }
    if (failed[id] || !snapshots.count(id)) return cache["idle"];
    LoadedClip decoded;
    if (!decodeInto(id, decoded)) {
        failed[id] = true;
        return cache["idle"];
    }
    cache[id] = std::move(decoded);
    touchLocked(id);
    evictLocked();
    return cache[id];
}

void PetPack::prefetch(const std::string& id) {
    clip(id);
}

void PetPack::setActiveClip(const std::string& id) {
    std::lock_guard<std::mutex> lock(mu);
    pinned = {"idle", id};
    evictLocked();
}

void PetPack::trimCache() {
    std::lock_guard<std::mutex> lock(mu);
    for (auto it = cache.begin(); it != cache.end();) {
        if (std::find(pinned.begin(), pinned.end(), it->first) == pinned.end()) it = cache.erase(it);
        else ++it;
    }
    lruOrder.erase(std::remove_if(lruOrder.begin(), lruOrder.end(), [&](const std::string& id) {
        return std::find(pinned.begin(), pinned.end(), id) == pinned.end();
    }), lruOrder.end());
}

int PetPack::cachedClipCount() {
    std::lock_guard<std::mutex> lock(mu);
    return int(cache.size());
}

int PetPack::stretchLimit() const {
    if (croppedFrames.empty()) return -1;
    return croppedFrames.front() - 2;
}

bool PetPack::stretchEnabled() const {
    int lim = stretchLimit();
    return (lim < 0 ? 6 : lim) >= 6;
}

std::string PetPack::stretchNote() const {
    if (croppedFrames.empty()) return "";
    std::ostringstream o;
    o << "伸懶腰第 " << croppedFrames.front() << "–" << croppedFrames.back() << " 格有 " << croppedFrames.size()
      << " 格觸頂，" << (stretchEnabled() ? "僅往返播放完整前段" : "已暫停播放") << "。";
    return o.str();
}
