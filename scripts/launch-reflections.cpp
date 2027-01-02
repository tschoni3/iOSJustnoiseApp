// Bake the launch wordmark from its vector silhouette. See render-launch.sh.
#include <png.h>
#include <algorithm>
#include <cmath>
#include <vector>
using namespace std;

constexpr int width = 794, height = 158, ss = 4;
constexpr int w = width * ss, h = height * ss;
using Bytes = vector<unsigned char>;
struct Surface { float x, y, z, coverage; };
using Grid = vector<float>;

static Bytes readMask(const char *file) {
    png_image image{};
    image.version = PNG_IMAGE_VERSION;
    if (!png_image_begin_read_from_file(&image, file) || image.width != w || image.height != h) abort();
    image.format = PNG_FORMAT_RGBA;
    Bytes data(PNG_IMAGE_SIZE(image));
    if (!png_image_finish_read(&image, nullptr, data.data(), 0, nullptr)) abort();
    return data;
}

static void save(const char *file, int x, int y, const Bytes &pixels) {
    png_image image{};
    image.version = PNG_IMAGE_VERSION;
    image.width = x; image.height = y; image.format = PNG_FORMAT_RGBA;
    if (!png_image_write_to_file(&image, file, 0, pixels.data(), 0, nullptr)) abort();
}

// Inflate each stroke under uniform pressure. A coarse solve followed by
// successive over-relaxation gives continuous curvature across letter joins.
static vector<Surface> inflate(const Bytes &mask) {
    Grid last;
    for (int step = 8; step; step /= 2) {
        const int W = w/step, H = h/step, stride = W+2;
        Grid u(stride*(H+2));
        vector<int> ink;
        for (int y=0;y<H;y++) for (int x=0;x<W;x++) {
            int k = (y+1)*stride+x+1;
            if (mask[4*((y*step+step/2)*w+x*step+step/2)+3] < 105) continue;
            ink.push_back(k);
            if (!last.empty()) u[k] = 4*last[(y/2+1)*(W/2+2)+x/2+1];
        }
        for (int n=0;n<100;n++) for (int k:ink) {
            float goal = 1.f + .25f*(u[k-1]+u[k+1]+u[k-stride]+u[k+stride]);
            u[k] += (goal-u[k]) * (n<64 ? 1.86f : 1.25f);
        }
        last.swap(u);
    }
    vector<Surface> surface(w*h);
    auto U = [&](int x,int y) { return last[(clamp(y,-1,h)+1)*(w+2)+clamp(x,-1,w)+1]; };
    for (int y=0;y<h;y++) for (int x=0;x<w;x++) {
        int i = y*w+x;
        float a = min(1.f,mask[i*4+3]/229.f);
        if (!a) continue;
        float dx = (U(x-2,y)-U(x+2,y))*.25f;
        float dy = (U(x,y+2)-U(x,y-2))*.25f;
        float dz = sqrtf(2*max(0.f,U(x,y)) + 1);
        float norm = 1/sqrtf(dx*dx+dy*dy+dz*dz);
        surface[i] = {dx*norm,dy*norm,dz*norm,a};
    }
    return surface;
}

static float sq(float x) { return x*x; }
static float band(float distance, float width) {
    const float d = distance/width;
    return abs(d) > 3 ? 0 : expf(-d*d);
}

// Static studio lighting. Offset the spectral samples slightly at grazing angles.
static float shade(Surface s, float u, int channel) {
    const float x = s.x, y = s.y, z = s.z;
    const float slide = .14f*sinf(5*u-1.5f);
    const float tilted = .70f*x+.72f*y;
    const float high = y - .12f*x + slide;
    const float low = y + .24f*x + .18f*sinf(9*u+1.5f);
    const float c = float(1-channel);
    const float dispersion = .041f*c - .012f*(1-c*c)*sinf(u*21+2);
    float light = .022f + (.035f-.015f*c)*band(z-.86f,.2f);
    light += (.11f-.04f*c)*band(high-.34f,.33f);
    light += (.36f-.1f*c)*band(high-.54f+dispersion,.2f);
    light += 1.26f*band(high-.57f+dispersion,.093f);
    light += .48f*band(high-.40f+2.2f*dispersion,.046f);
    light += 1.07f*band(low+.69f+1.25f*dispersion,.066f);
    light += .36f*band(low+.56f+1.5f*dispersion,.15f);
    light += (.35f-.15f*c)*band(tilted+.52f-slide+dispersion,.17f);
    light += .97f*band(tilted+.5f-slide+dispersion,.044f);
    light += .63f*band(z-.36f-.055f*x+dispersion,.112f);
    light += .32f*band(z-.44f+.06f*y+2*dispersion,.078f);
    light += .5f*band(z,.17f);
    light += .09f*(1-c*c)*band(z-.51f,.16f);
    light += .28f*band(z-.51f+.033f*c,.1f)*band(high+.46f,.28f);
    return min(1.15f,light*.65f+.85f*band(z-.27f+.016f*c,.047f));
}

// Subtract a circular erosion from the original silhouette. At a 25 pt logo
// height this gives a uniform 0.47 pt stroke, including inside letter counters.
static Bytes outline(const Bytes &base) {
    Bytes rim(width*height*4);
    constexpr int radius = 3;
    for (int y=0;y<height;y++) for (int x=0;x<width;x++) {
        const int k = 4*(y*width+x);
        unsigned char inside = base[k+3];
        for (int j=-radius;j<=radius;j++) for (int i=-radius;i<=radius;i++) {
            if (i*i+j*j > radius*radius) continue;
            if (x+i<0 || y+j<0 || x+i>=width || y+j>=height) inside = 0;
            else inside = min(inside,base[4*((y+j)*width+x+i)+3]);
        }
        rim[k] = rim[k+1] = rim[k+2] = 255;
        rim[k+3] = base[k+3] - inside;
    }
    return rim;
}

int main(int argc, char **argv) {
    if (argc != 4) return 1;
    auto surface = inflate(readMask(argv[1]));
    Bytes base(width*height*4);
    for (int y=0;y<height;y++) for (int x=0;x<width;x++) {
        float rgb[3] = {}, coverage = 0;
        for (int dy=0;dy<ss;dy++) for (int dx=0;dx<ss;dx++) {
            int xx = ss*x+dx, yy = ss*y+dy;
            Surface s = surface[yy*w+xx];
            if (!s.coverage) continue;
            coverage += s.coverage;
            for (int c=0;c<3;c++)
                rgb[c] += s.coverage*sq(shade(s,float(xx)/w,c));
        }
        if (!coverage) continue;
        int k = 4*(y*width+x);
        for (int c=0;c<3;c++)
            base[k+c] = roundf(255*min(1.f,sqrtf(rgb[c]/coverage)));
        base[k+3] = roundf(255*coverage/(ss*ss));
    }
    save(argv[2],width,height,base);
    save(argv[3],width,height,outline(base));
}
