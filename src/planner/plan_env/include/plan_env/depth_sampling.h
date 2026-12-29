#pragma once

#include <cstdint>

namespace plan_env
{
// All distances except the raw uint16 samples are in metres.
struct DepthSampling
{
  int step;
  int margin;
  double scale;
  bool filter;
  double minimum;
  double maximum;
  double ray_limit;

  template <class Emit>
  void sampleRow(const std::uint16_t *row, int cols, Emit emit) const
  {
    // A missing return is not evidence of free space.
    for (int u = margin; u < cols - margin; u += step)
    {
      const auto raw = row[u];
      if (!raw)
        continue;
      double depth = raw / scale;
      if (filter && depth < minimum)
        continue;
      if (filter && depth > maximum)
        depth = ray_limit + 0.1;
      emit(u, depth);
    }
  }
};
} // namespace plan_env
