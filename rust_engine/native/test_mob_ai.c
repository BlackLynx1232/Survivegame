#include "mob_ai.h"
#include "boat.h"

#include <assert.h>
#include <stdint.h>

static void test_wander(void)
{
    uint32_t value;

    for (value = 0U; value < 100U; ++value) {
        assert(survive_mob_decide(INT32_MIN, INT32_MAX, 0U, value) ==
               (int32_t)(value % 9U));
        assert(survive_mob_decide(INT32_MAX, INT32_MIN, 0U, value) ==
               (int32_t)(value % 9U));
    }
    assert(survive_mob_decide(0, 0, 0U, UINT32_MAX) == (int32_t)(UINT32_MAX % 9U));
}

static void test_flee(void)
{
    assert(survive_mob_decide(0, 0, 1U, 4U) == SURVIVE_MOB_STAY);
    assert(survive_mob_decide(1, 0, 1U, 0U) == SURVIVE_MOB_LEFT);
    assert(survive_mob_decide(-1, 0, 1U, 0U) == SURVIVE_MOB_RIGHT);
    assert(survive_mob_decide(0, 1, 1U, 0U) == SURVIVE_MOB_UP);
    assert(survive_mob_decide(0, -1, 1U, 0U) == SURVIVE_MOB_DOWN);

    assert(survive_mob_decide(5, -4, 1U, 0U) == SURVIVE_MOB_DOWN_LEFT);
    assert(survive_mob_decide(-4, 5, 1U, 0U) == SURVIVE_MOB_UP_RIGHT);
    assert(survive_mob_decide(-5, 5, 1U, 0U) == SURVIVE_MOB_UP_RIGHT);
    assert(survive_mob_decide(5, -5, 1U, 0U) == SURVIVE_MOB_DOWN_LEFT);

    assert(survive_mob_decide(INT32_MIN, INT32_MAX, 1U, 0U) ==
           SURVIVE_MOB_UP_RIGHT);
    assert(survive_mob_decide(INT32_MAX, INT32_MIN, 1U, 0U) ==
           SURVIVE_MOB_DOWN_LEFT);
    assert(survive_mob_decide(INT32_MIN, INT32_MIN, UINT32_MAX, UINT32_MAX) ==
           SURVIVE_MOB_DOWN_RIGHT);
    assert(survive_mob_decide(INT32_MAX, INT32_MAX, 1U, 0U) ==
           SURVIVE_MOB_UP_LEFT);

    assert(survive_mob_decide(3, -7, 1U, 0U) ==
           survive_mob_decide(3, -7, UINT32_MAX, UINT32_MAX));
    assert(survive_mob_decide(3, -7, 1U, 0U) ==
           survive_mob_decide(3, -7, 1U, 0U));
}

int main(void)
{
    test_wander();
    test_flee();
    assert(survive_mob_graze(0U, 0U) == 1);
    assert(survive_mob_graze(0U, 12U) == 1);
    assert(survive_mob_graze(0U, 1U) == 0);
    assert(survive_mob_graze(1U, 0U) == 0);
    assert(survive_mob_graze(UINT32_MAX, UINT32_MAX) == 0);
    assert(survive_boat_can_move(1, 0, 1, 1, 0) == 1);
    assert(survive_boat_can_move(1, 1, 1, 1, 0) == 1);
    assert(survive_boat_can_move(1, 0, 0, 1, 0) == 0);
    assert(survive_boat_can_move(1, 0, 1, 0, 0) == 0);
    assert(survive_boat_can_move(1, 0, 1, 1, 1) == 0);
    assert(survive_boat_can_move(INT32_MIN, 0, 1, 1, 0) == 0);
    return 0;
}
