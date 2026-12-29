#include <plan_env/depth_sampling.h>
#include <cassert>
#include <cmath>
#include <utility>
#include <vector>

using Samples = std::vector<std::pair<int, double>>;

static Samples sample(const std::vector<std::uint16_t> &row, bool filter = true, int margin = 0)
{
  plan_env::DepthSampling config{2, margin, 1000.0, filter, 0.2, 5.0, 5.0};
  Samples points;
  config.sampleRow(row.data(), row.size(), [&](int u, double depth) {
    points.emplace_back(u, depth);
  });
  return points;
}

int main()
{
  const Samples one{{0, 1.0}};
  assert(sample({1000, 0, 0}) == one);
  assert(sample({1000}) == one);
  assert(sample({1000, 0, 1000}).front() == one.front());
  assert(sample({0, 0, 0}).empty());
  assert(sample({100, 0, 199}).empty());
  assert(sample({6000}).front().second == 5.1);
  const Samples unfiltered{{0, 1.0}, {2, 3.0}};
  assert(sample({1000, 2000, 3000}, false) == unfiltered);
  const Samples bordered{{1, 1.0}, {3, 2.0}};
  assert(sample({0, 1000, 0, 2000, 0}, true, 1) == bordered);
  assert(sample(std::vector<std::uint16_t>(1281, 1000)).size() == 641);
}
