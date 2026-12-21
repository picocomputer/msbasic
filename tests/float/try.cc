// CMake compiles this to see whether the float tests can be built.
#include <quadmath.h>
int main() { return sqrtq(4) == 2 ? 0 : 1; }
