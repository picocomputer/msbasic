// ftest IMAGE ROUTINE single|double : one of fp.s's routines at one size, pass or fail.
// IMAGE is a built dialect, dialect-4 without its .bin: the routines are called where they lie
// in BASIC, in a 65C02 emulator, each call from junk in the memory and registers they own. An
// error is seen where it would reach ERROR (dialect 4 goes straight there on Overflow too).
#include "../../tools/fpconst/fp.h"
#include "emu.h"
#include <functional>
#include <random>
#include <string>
#include <vector>
Knobs K; Cnt C;
static Cpu u; static int N; static bool D; static std::mt19937_64 R(77);
static int FAC, ARG, ERROR; static int err; static Q mxv, mnv; static long tried, wrong;
static int OVF, DIV, BAD;
typedef std::function<Q()> G; typedef std::function<Q(Q, Q)> Fn;

static Q ur() { return ldexpq((Q)(R() >> 1), -63); }
static void size(bool d) { D = d; N = d ? 8 : 4; K.P = 8*N - 8; K.G = 8; mnv = ldexpq(1, -128); mxv = (1 - ldexpq(1, -K.P))*ldexpq(1, 127); u.call(u.at(d ? "fp_dbl" : "fp_sng")); u.m[u.at("VALTYP")] = d ? 0x40 : 0; }
// FAC or ARG: the sign, the exponent (at p), the mantissa
static void put(int p, F a) { for (int i = -1; i < 9; i++) u.m[p+i] = R(); u.m[p] = a.m ? a.e + 128 : 0; u.m[p-1] = a.m ? a.s << 7 | (R() & 127) : R(); if (a.m) for (int i = 0; i < N; i++) u.m[p+1+i] = a.m >> (8*(N-1-i)); }
static Q val() { F a; if (!u.m[FAC]) return 0; a.e = u.m[FAC] - 128; a.s = u.m[FAC-1] >> 7; for (int i = 0; i < N; i++) a.m = a.m << 8 | u.m[FAC+1+i]; return toq(a); }
static void fill(const char *from, int n) { int a = u.at(from); for (int i = 0; i < n; i++) u.m[a+i] = R(); }
static void junk() { fill("fp_stk", u.at("fp_cn") - u.at("fp_stk") + 1); fill("fp_r", 16); fill("fp_u", u.at("fp_sg") - u.at("fp_u") + 1); fill("fp_t0", 40); u.x = R(); u.y = R(); u.c = R() & 1; err = 0; }
static int iks() { return (int16_t)(u.m[FAC+2] << 8 | u.m[FAC+3]); }
static bool call(const char *l) { u.stop = ERROR; u.call(u.at(l)); if (u.stopped) { err = u.x; return true; } return !u.bad && u.s == 0xff; }
static void run(const char *l, Q x, Q y) { junk(); bool p = !strcmp(l, "FPWRT"); put(FAC, inp(p ? y : x)); put(ARG, inp(p ? x : y)); u.m[u.at("VALTYP")] = D ? 0x40 : 0; if (!call(l)) { wrong++; printf("%s(%.17g, %.17g) did not return\n", l, (double)x, (double)y); } }
static void check(bool ok, const char *l, Q x, Q y, Q got, Q want, int err) { tried++; if (ok) return; if (wrong++ < 5) printf("%s: A=%.17g B=%.17g got %.17g want %.17g (ERR %d)\n", l, (double)x, (double)y, (double)got, (double)want, err); }
// a number with a nasty mantissa: one bit, all ones, or few bits
static F nasty(int e) { F a; a.m = R(); int k = R()%4; if (!k) a.m = 0; if (k == 1) a.m = ~0ull; if (k == 2) a.m &= ~0ull << (R()%64); a.m |= 1ull << 63; a.m >>= 64 - 8*N; a.m &= ~0xffull; a.e = e; a.s = R() & 1; return a; }
static int lim(int e) { return e < -127 ? -127 : e > 127 ? 127 : e; }
static Q any() { return toq(nasty((int)(R()%255) - 127)); }
static G log_(double a, double b, bool sg = true) { return [=] { Q x = expq(logq((Q)a) + (logq((Q)b) - logq((Q)a))*ur()); return sg && (R() & 1) ? -x : x; }; }
static G lin(double a, double b) { return [=] { return a + (b - a)*ur(); }; }
static G whole(int a, int b) { return [=] { return (Q)(a + (int)(R()%(b - a + 1))); }; }
// the nearest number the format has, and the error that goes with it
static Q fit(Q x, int &e) { e = 0; Q y = toq(inp(x)); if (fabsq(y) > mxv) { e = OVF; return x < 0 ? -mxv : mxv; } if (fabsq(x) >= mnv) return y; return fabsq(x) > mnv/2 ? (x < 0 ? -mnv : mnv) : 0; }
static Q root(Q x) { F a = inp(x); if (!a.m) return 0; u128 m = a.m >> K.G; int sh = K.P + 2; if ((a.e + sh + K.P) & 1) sh--; u128 v = m << sh, rt = 0; for (int b = K.P + 1; b >= 0; b--) { u128 t = rt | (u128)1 << b; if (t*t <= v) rt = t; } F r = mk(0, rt, (a.e - K.P - sh)/2, rt*rt != v, K.P, K.W(), 1); return toq(r); }
static void exact(const char *l, int kind) {
  for (int i = 0; i < 100000; i++) { int m = R()%4, e = m == 0 ? (int)(R()%6) - 127 : m == 1 ? 127 - (int)(R()%6) : (int)(R()%255) - 127, f = m == 3 ? (int)(R()%255) - 127 : kind < 2 ? e - (int)(R()%70) + (int)(R()%3) : (R() & 1 ? 127 : -128) + (kind == 2 ? -e : e) + (int)(R()%5) - 2;
    F a = nasty(e), b = nasty(lim(f)); if (R()%300 == 0) a = F(); if (R()%300 == 0) b = F(); if (kind < 2 && R()%3 == 0 && a.m) { b = a; b.s ^= kind == 0; b.m ^= 256ull << (R()%(K.P - 1)); b.m |= 1ull << (8*N - 1); }
    if (kind < 2 && i%50 == 0) { a.m = ((u64)-1 >> (64 - 8*N)) & ~0xffull; a.m ^= (R()%256) << 8; a.e = e = lim(e) > 100 ? 0 : lim(e) < -100 ? 0 : e; b.m = (R() >> (64 - 8*N) | 1ull << (8*N - 1)) & ~0xffffull | 0x100; b.e = e - 8; b.s = a.s ^ (kind == 1); }   // the sum carries, and the bit that falls off is the last of B
    if (kind == 4) a.s = 0; Q x = toq(a), y = toq(b), w; int want = 0;
    if (kind == 3 && x == 0) { want = DIV; w = 0; } else w = kind == 0 ? fit(y + x, want) : kind == 1 ? fit(y - x, want) : kind == 2 ? fit(x*y, want) : kind == 3 ? fit(y/x, want) : root(x);
    run(l, x, y); check(err == want && (want || val() == w), l, x, y, val(), w, err); } }
// a function: within lim epsilons (of 1 when abs_), or the right end of the range and the right error
static void func(const char *l, G gx, G gy, Fn f, double most, int n, bool abs_ = false) { double worst = 0;
  for (int i = 0; i < n; i++) { Q x = toq(inp(gx())), y = gy ? toq(inp(gy())) : 0, t = f(x, y); if (isnanq(t) || fabsq(x) > mxv || fabsq(y) > mxv) continue; run(l, x, y); Q g = val(); int er = err; bool ok;
    if (isinfq(t) || fabsq(t) >= mxv*(1 - 4e-7Q)) ok = er == OVF || (fabsq(t) < mxv*(1 + 4e-7Q) && fabsq(g/t - 1) < 1e-6Q);
    else if (!abs_ && fabsq(t) < mnv*(1 + 1e-6Q)) ok = !er && fabsq(g) <= mnv*(1 + 1e-6Q) && !(fabsq(t) > mnv*.51Q && g == 0) && !(fabsq(t) < mnv*.49Q && g != 0);
    else { double e = (double)(fabsq(g - t)/(abs_ ? 1 : fabsq(t))*ldexpq(1, K.P - 1)); if (e > worst) worst = e; ok = !er && e <= most; }
    check(ok, l, x, y, g, t, er); }
  printf("  %s: worst %.3f epsilons, limit %.2f\n", l, worst, most); }
static void is(const char *l, Q x, Q y, Q want, int e = 0) { run(l, x, y); check(err == e && (e || val() == toq(inp(want))), l, x, y, val(), want, err); }

int main(int c, char **v) {
  if (c < 4 || !u.load(v[1])) { puts("ftest LIB ROUTINE single|double"); return 2; }
  std::string t = v[2]; FAC = u.at("FAC"); ARG = u.at("ARG"); ERROR = u.at("ERROR"); OVF = u.at("ERR_OVERFLOW"); DIV = u.at("ERR_ZERODIV"); BAD = u.at("ERR_ILLQTY"); size(v[3][0] == 'd');
  const double big = D ? 1.1 : 1.4; const int n = 12000; G tiny = [] { return toq(nasty((int)(R()%120) - 127)); };
  Fn Sin = [](Q x, Q) { return sinq(x); }, Cos = [](Q x, Q) { return cosq(x); }, Tan = [](Q x, Q) { return tanq(x); }, Atn = [](Q x, Q) { return atanq(x); }, Log = [](Q x, Q) { return logq(x); }, Exp = [](Q x, Q) { return expq(x); }, Pow = [](Q x, Q y) { return powq(x, y); };
  if (t == "add") exact("FADDT", 0);
  else if (t == "sub") exact("FSUBT", 1);
  else if (t == "mul") exact("FMULTT", 2);
  else if (t == "div") { exact("FDIVT", 3); for (int i = 0; i < 40; i++) is("FDIVT", 0, 0, mxv, DIV); }
  else if (t == "sqr") { exact("SQR", 4); for (int i = 1; i < 2000; i++) is("SQR", (Q)i*i, 0, i); is("SQR", -1, 0, 0, BAD); is("SQR", 0, 0, 0); }
  else if (t == "sin") { func("SIN", log_(1e-4, 1.5), nullptr, Sin, .7, n); func("SIN", tiny, nullptr, Sin, .6, n/2); func("SIN", log_(1.5, 1000), nullptr, Sin, 1.3, n, true); is("SIN", 0, 0, 0); }
  else if (t == "cos") { func("COS", log_(1e-4, 1.5), nullptr, Cos, .7, n); func("COS", tiny, nullptr, Cos, .6, n/2); func("COS", log_(1.5, 1000), nullptr, Cos, 1.3, n, true); is("COS", 0, 0, 1); }
  else if (t == "tan") { func("TAN", log_(1e-4, 1.5), nullptr, Tan, .75, n); func("TAN", tiny, nullptr, Tan, .6, n/2); func("TAN", lin(1.7, 4.6), nullptr, [](Q x, Q) { Q r = tanq(x); return fabsq(r) < .1Q || fabsq(r) > 10 ? nanq("") : r; }, 2, n); is("TAN", 0, 0, 0); }
  else if (t == "atn") { func("ATN", log_(1e-6, 1e6), nullptr, Atn, .7, n); func("ATN", any, nullptr, Atn, .7, n/2); is("ATN", 0, 0, 0); is("ATN", 1, 0, M_PI_4q); is("ATN", -1, 0, -M_PI_4q); }
  else if (t == "log") { func("LOG", log_(1e-38, 1e38, false), nullptr, Log, .6, n); func("LOG", lin(.75, 1.25), nullptr, Log, .6, n); is("LOG", 1, 0, 0); is("LOG", 0, 0, 0, BAD); is("LOG", -2, 0, 0, BAD); }
  else if (t == "exp") { func("EXP", log_(1e-3, 87), nullptr, Exp, .65, n); func("EXP", lin(-95, 95), nullptr, Exp, .65, n/2); func("EXP", any, nullptr, Exp, .65, n/2); is("EXP", 0, 0, 1); }
  else if (t == "pow") { const int m = 4000; func("FPWRT", log_(.05, 50, false), log_(.1, 20), Pow, big, m); func("FPWRT", [] { return fabsq(any()); }, lin(-40, 40), Pow, big, m); func("FPWRT", [] { return fabsq(any()); }, any, Pow, big, m); func("FPWRT", any, whole(-70, 70), Pow, big, m); func("FPWRT", any, whole(-50000, 50000), Pow, big, m);
    func("FPWRT", lin(.98, 1.02), lin(-4000, 4000), Pow, big, m); func("FPWRT", [] { return 1 + ldexpq(2*ur() - 1, -(int)(R()%(K.P - 2))); }, [] { return ldexpq(2*ur() - 1, (int)(R()%70)); }, Pow, big, m);
    static Q lx; func("FPWRT", [] { lx = (.34657359Q + (ur() - .5Q)*1e-4Q)*(R() & 1 ? 1 : -1); return expq(lx); }, [] { return (75 + 12.5Q*ur())*(R() & 1 ? 1 : -1)/lx; }, Pow, big, 3*m);   // the ends of LOG's range, and a big result
    for (int i = 1; i < 60; i++) for (int j = 1; j < 12; j++) { Q e = powq(i, j); if (e >= ldexpq(1, K.P)) break; is("FPWRT", i, j, roundq(e)); }
    is("FPWRT", 0, 2, 0); is("FPWRT", 5, 0, 1); is("FPWRT", 0, 0, 1); is("FPWRT", 10, -2, .01Q); is("FPWRT", -2, 3, -8); is("FPWRT", 1e20Q, -2, 0); is("FPWRT", 0, -3, mxv, DIV); is("FPWRT", -2, .5Q, 0, BAD); }
  else if (t == "int") { for (int i = 0; i < 60000; i++) { Q x = toq(inp(log_(1e-2, D ? 1e17 : 1e8)())); if (R() & 1) x = floorq(x); is("INT", x, 0, floorq(x)); } for (Q x : {-.5Q, -2.5Q, .5Q, (Q)-3, (Q)0}) is("INT", x, 0, floorq(x)); }
  else if (t == "cmp") { for (int i = 0; i < 60000; i++) { F a = nasty((int)(R()%255) - 127), b = R() & 1 ? nasty((int)(R()%255) - 127) : a; if (R()%3 == 0) b.m ^= 256ull << (R()%(K.P - 1)); if (R()%50 == 0) a = F(); if (R()%50 == 0) b = F(); Q x = toq(a), y = toq(b); run("fp_cmp", x, y); int g = (int8_t)u.a, w = (x > y) - (x < y); check(g == w, "fp_cmp", x, y, g, w, 0); } }
  else if (t == "toint") { for (int i = -70000*8; i <= 70000*8; i += 1 + R()%7) { Q x = i/8.Q; if (R()%9 == 0) x = (Q[]){32767.5Q, -32768.5Q, 32767.375Q, -32768.375Q, -32768, 32768, 65535.5Q, -65535.5Q}[R()%8]; Q a = fabsq(x);
      for (int fl = 0; fl < 2; fl++) { Q w = fl ? floorq(x) : x < 0 ? -floorq(a + .5Q) : floorq(a + .5Q); bool out = w > 32767 || w < -32768; run(fl ? "FITINT" : "FITRND", x, 0); check(u.c == out && (out || iks() == (int)w), fl ? "FITINT" : "FITRND", x, 0, iks(), w, u.c); } } }
  else if (t == "fromint") { for (int i = -32768; i < 32768; i++) { junk(); u.a = i >> 8; u.y = i; bool ok = call("GIVAYF"); check(ok && val() == i, "GIVAYF", i, 0, val(), i, 0); junk(); u.a = i >> 8; u.y = i; ok = call("o3_uflt"); check(ok && val() == (i & 0xffff), "o3_uflt", i, 0, val(), i & 0xffff, 0); } }
  else if (t == "pack") { int k = D ? 8 : 4; for (int i = 0; i < 40000; i++) { Q x = R()%9 ? any() : 0; int p = 0x0a00 + R()%600; for (int q = -2; q < 12; q++) u.m[p+q] = 0xA5; junk(); put(FAC, inp(x)); u.x = p; u.y = p >> 8; bool ok = call(D ? "dstore" : "STORE_FAC_AT_YX"); for (int q = -2; q < 12; q++) if ((q < 0 || q >= k) && u.m[p+q] != 0xA5) ok = false; if (x == 0) for (int q = 0; q < k; q++) if (u.m[p+q]) ok = false;
      junk(); for (int q = -1; q < 9; q++) u.m[FAC+q] = R(); u.a = p; u.y = p >> 8; ok = call(D ? "dload_fac" : "LOAD_FAC_FROM_YA") && ok; check(ok && val() == x && (x == 0 || !u.m[FAC+k]), "stored, loaded", x, 0, val(), x, 0); } }
  else if (t == "convert") { for (int i = 0; i < 60000; i++) { size(true); F a = nasty((int)(R()%255) - 127); if (R()%9 == 0) a.e = 127; if (R() & 1) { a.m &= ~0xffffffffffull; a.m |= (u64[]){0x8000000000, 0x8000000000 | 256ull << (R()%31), 0x7fffffff00, 0}[R()%4]; } Q x = toq(a); if (R()%200 == 0) x = 0; junk(); put(FAC, inp(x)); bool ok = call("FRCSNG"); int e = err; size(false); int want; Q w = fit(x, want); check(ok && e == want && (want || val() == w), "FRCSNG", x, 0, val(), w, e); if (want) continue; ok = call("CDBLF"); size(true); check(ok && val() == w, "CDBLF", w, 0, val(), w, 0); } }
  // numbers from text and to text (float.s ten_num, numout.s)
  else if (t == "read") { const int T = 150000, most = D ? 19 : 19; long off = 0, far = 0; for (int i = 0; i < T; i++) { int nd = 1 + R()%most; u64 n = R(); u64 m = 1; for (int k = 0; k < nd; k++) m *= 10; n %= m; if (!n) n = 1; int e = i%3 ? (int)(R()%27) - 13 - nd/2 : (int)(R()%76) - 38 - nd + 1;
      Q x = (Q)n*powq(10, e); if (fabsq(x) > mxv*.999Q || x < mnv*1.01Q) continue; bool one = e >= -27 && e <= 27; junk(); fill("fin_type", 15); u.m[u.at("VALTYP")] = D ? 0x40 : 0; u.m[FAC-1] = 0; for (int k = 0; k < 8; k++) u.m[FAC+1+k] = n >> (56 - 8*k); u.m[u.at("crunch_sp")] = 0; u.a = e;
      bool ok = call("ten_num"); Q w = e < 0 ? toq(inp((Q)n/powq(10, -e))) : toq(inp(x)), g = val(); tried++; bool near = ok && g == w; if (!near && ok && D && !one) { far++; if (fabsq(g - w) < fabsq(w)*ldexpq(1, -55)*1.01Q) { off++; near = true; } } if (!near && wrong++ < 5) printf("read: %lluE%d got %.20g want %.20g\n", (unsigned long long)n, e, (double)g, (double)w); }
    if (off) printf("  past 10^27: %ld the number next to the nearest\n", off); }
  else if (t == "digits") { const int w = D ? 18 : 9; long off = 0; for (int i = 0; i < 100000; i++) { F a = nasty((int)(R()%255) - 127); if (i%3) a.e = (int)(R()%60) - 30; a.s = 0; Q x = toq(a); junk(); fill("fin_type", 15); u.m[u.at("VALTYP")] = D ? 0x40 : 0; put(FAC, a); bool ok = call("no_digits"); int k = (int8_t)u.m[u.at("dfo_k")], p = u.at("dfo_d"); Q g = 0; for (int q = 0; q < w; q++) { int c = u.m[p+q]; if (c > 9) ok = false; g = g*10 + c; } ok = ok && u.m[p] != 0;
      Q y = k > w ? x/powq(10, k - w) : x*powq(10, w - k), fl = floorq(y); if (y - fl > 1 - 1e-12Q) fl += 1; Q h = y - fl; int half = u.m[p+w]; tried++; bool one = abs(w - k) <= 27; bool good = ok && g == fl && (fabsq(h - .5Q) < 1e-10Q || (half == 5) == (h >= .5Q)); if (!good && ok && D && !one && fabsq(g + (half == 5 ? .5Q : 0) - y) < 2) { off++; good = true; } if (!good && wrong++ < 5) printf("digits: %.20g got %.20g (%d)E%d want %.20g\n", (double)x, (double)g, half, k, (double)y); }
    if (off) printf("  past 10^27: %ld with the 18th digit off\n", off); }
  else if (t == "list") { int hist[20] = {}; long off = 0; for (int i = 0; i < 60000; i++) { F a = nasty((int)(R()%255) - 127); if (i%3) a.e = (int)(R()%60) - 30; a.s = 0; if (i%4 == 0) { char z[40]; snprintf(z, 40, "%lluE%d", (unsigned long long)(R()%(D ? 10000000000000000ull : 10000000ull)) + 1, (int)(R()%30) - 20); Q q = strtoflt128(z, 0); a = inp(q); } if (a.e == 0 && a.m == 0) continue; Q x = toq(a); junk(); fill("fin_type", 15); u.m[u.at("VALTYP")] = D ? 0x40 : 0; u.m[u.at("num_nx")] = 0; u.m[u.at("crunch_sp")] = 0; put(FAC, a); int fe = u.at("FOUTBUF_END"), w0 = u.m[fe], w1 = u.m[fe+1]; bool ok = call("num_list"); if (u.m[fe] != w0 || u.m[fe+1] != w1) { ok = false; u.m[fe] = w0; u.m[fe+1] = w1; } char b[64]; int p = u.at("FOUTBUF") + 1, n = 0; while (n < 60 && u.m[p+n]) { b[n] = u.m[p+n]; n++; } b[n] = 0; int nd = 0; bool lead = true, ex = false; for (char *q = b; *q; q++) { if (*q == 'D') *q = 'E'; if (*q == 'E') ex = true; if (!ex && *q >= '0' && *q <= '9') { if (*q != '0') lead = false; if (!lead) nd++; } } char last = n ? b[n-1] : 0; if (last == '!' || last == '#') b[n-1] = 0; hist[nd < 20 ? nd : 19]++;
      Q y = strtoflt128(b, 0); tried++;
      // the fewest digits: with one less, the nearest such number must be another; or it is the exact value
      char t[64]; int sig = 1; for (; sig < 20; sig++) { char f[16]; sprintf(f, "%%.%dQe", sig - 1); quadmath_snprintf(t, 64, f, y); if (fabsq(strtoflt128(t, 0) - y) < y*1e-28Q) break; }
      // a double's digits times a power of ten past 27: ten_num's number may be the one next to the nearest (float.s),
      // so the digits LIST checked with it may read as that one here, and may be one more than the fewest
      const char *te = strchr(t, 'e'); int p10 = (te ? atoi(te + 1) : 0) - (sig - 1); bool one = !D || (p10 >= -27 && p10 <= 27), same = toq(inp(y)) == x;
      if (sig > 1 && y != x && one) { char f[16]; sprintf(f, "%%.%dQe", sig - 2); quadmath_snprintf(t, 64, f, x); if (toq(inp(strtoflt128(t, 0))) == x) ok = false; }
      if (!same && !one && fabsq(toq(inp(y)) - x) < fabsq(x)*ldexpq(1, -55)*1.01Q) { off++; same = true; }
      if (!(ok && same && nd <= (D ? 18 : 9)) && wrong++ < 5) printf("list: %.20g lists %s\n", (double)x, b); } printf("  digits listed:"); for (int i = 1; i < 20; i++) if (hist[i]) printf(" %d:%d", i, hist[i]); puts("");
    if (off) printf("  past 10^27: %ld read as the number next to the nearest\n", off); }
  else { printf("no routine %s\n", t.c_str()); return 2; }
  printf("%s %s: %ld tried, %ld wrong\n", v[3], t.c_str(), tried, wrong); return wrong != 0;
}
