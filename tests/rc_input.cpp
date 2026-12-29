#include "input.h"
#include <cassert>

int main()
{
  ros::Time::init();
  RC_Data_t rc;
  mavros_msgs::RCInPtr msg(new mavros_msgs::RCIn);
  for (auto off_center : {1250, 1750})
  {
    for (int mask = 0; mask < 16; ++mask)
    {
      msg->channels = {1500, 1500, 1500, 1500, 2000, 2000, 1500, 1000};
      for (int i = 0; i < 4; ++i)
        if (mask & (1 << i))
          msg->channels[i] = off_center;
      rc.feed(msg);
      assert(!rc.rcv_stamp.isZero());
      assert(rc.check_centered() == (mask == 0));
    }
  }
  msg->channels = {1375, 1625, 1500, 1500, 2000, 2000, 1500, 1000};
  rc.feed(msg);
  assert(rc.check_centered());
  msg->channels[2] = 0;
  rc.feed(msg);
  assert(rc.rcv_stamp.isZero() && !rc.is_hover_mode);
  for (int size = 0; size < 8; ++size)
  {
    msg->channels.assign(size, 1500);
    rc.feed(msg);
    assert(rc.rcv_stamp.isZero() && !rc.enter_command_mode);
  }
}
