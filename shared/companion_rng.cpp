#include "companion_rng.hpp"
#include <random>

static std::mt19937 rng{std::random_device{}()};

double companionRnd(double a, double b) {
    if (b <= a) return a;
    return std::uniform_real_distribution<double>(a, b)(rng);
}

unsigned companionRng() {
    return rng();
}
