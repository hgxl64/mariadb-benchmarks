-- ============================================================================
-- JSON search benchmark
-- tests performance of JSON serch operation
-- optionally with indexed virtual column
-- ============================================================================

-- (w) Axel XL Schwenke for MariaDB corporation

-- $Id$

require("json_common")

function event()
   local t = sysbench.rand.uniform(1, sysbench.opt.tables)

      if sysbench.opt.use_virtual_index then

         -- Indexed virtual column scan
         local st = status_list[sysbench.rand.uniform(1, 4)]
         con:query(string.format(
            "SELECT id, v_status FROM sbtest_json%d WHERE v_status = '%s' LIMIT 20", t, st))
      else

         -- Unindexed full-scan search via JSON_CONTAINS
         local target_tag = string.format('"tag_%d"', sysbench.rand.uniform(1, 10))
         con:query(string.format(
            "SELECT id FROM sbtest_json%d WHERE JSON_CONTAINS(doc, '%s', '$.tags') = 1 LIMIT 20", t, target_tag))
      end

end
