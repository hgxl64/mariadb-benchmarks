-- ============================================================================
-- JSON point update benchmark
-- tests performance of JSON update
-- optionally updates an indexed virtual column
-- ============================================================================

require("json_common")

function event()
   local t = sysbench.rand.uniform(1, sysbench.opt.tables)

   con:query("BEGIN")

   for i = 1, sysbench.opt.batch_size do
      local row_id = sysbench.rand.default(1, sysbench.opt.table_size)
      local new_score = sysbench.rand.uniform(1, 1000)
      local new_status = (new_score % 2 == 0) and "ACTIVE" or "CLOSED"
      con:query(string.format(
         "UPDATE sbtest_json%d SET doc = JSON_SET(doc, '$.profile.score', %d, '$.profile.status', '%s') WHERE id = %d",
         t, new_score, new_status, row_id))
   end

   con:query("COMMIT")

end
