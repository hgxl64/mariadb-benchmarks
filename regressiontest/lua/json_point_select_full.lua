-- ============================================================================
-- JSON point select benchmark
-- tests performance dumping JSON
-- ============================================================================

-- (w) Axel XL Schwenke for MariaDB corporation

-- $Id$

require("json_common")

function event()
   local t = sysbench.rand.uniform(1, sysbench.opt.tables)
   local row_id = sysbench.rand.default(1, sysbench.opt.table_size)

   con:query(string.format("SELECT JSON_UNQUOTE(doc) FROM sbtest_json%d WHERE id = %d", t, row_id))

end
