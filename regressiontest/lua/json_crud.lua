#!/usr/bin/env sysbench
-- ============================================================================
-- Benchmark: JSON CRUD operations for MariaDB vs. MySQL
-- Compatible with sysbench 1.0+
-- ============================================================================

if sysbench.cmdline.command == nil then
   error("Command is required. Supported commands: prepare, run, cleanup, help")
end

-- ----------------------------------------------------------------------------
-- Command-line options
-- ----------------------------------------------------------------------------
sysbench.cmdline.options = {
   tables = {"Number of tables", 1},
   table_size = {"Number of rows per table", 10000},
   json_doc_size = {"Approximate JSON payload size: 'small' (~500B), 'medium' (~4KB), 'large' (~16KB)", "small"},
   use_virtual_index = {"Create a virtual generated column with B-Tree index", false},
   point_selects = {"Number of JSON point selects per transaction", 10},
   search_selects = {"Number of unindexed JSON search queries per transaction", 1},
   updates = {"Number of JSON field updates (JSON_SET) per transaction", 1},
}

-- ----------------------------------------------------------------------------
-- JSON Payload Generator
-- ----------------------------------------------------------------------------
local function generate_json_doc(id, size_category)
   local padding = ""
   if size_category == "medium" then
      -- ~3.5 KB padding to test inline InnoDB page boundary
      padding = string.rep("x", 3500)
   elseif size_category == "large" then
      -- ~15 KB padding to force off-page / LOB overflow storage
      padding = string.rep("y", 15000)
   else
      padding = "short_text_payload"
   end

   local status_list = {"ACTIVE", "PENDING", "SUSPENDED", "CLOSED"}
   local status = status_list[(id % 4) + 1]
   local score = (id * 17) % 1000

   return string.format(
      '{"user_id": %d, "profile": {"name": "user_%d", "status": "%s", "score": %d}, "tags": ["tag_%d", "category_%d"], "meta": {"payload": "%s"}}',
      id, id, status, score, id % 10, id % 5, padding
   )
end

-- ----------------------------------------------------------------------------
-- Setup / Prepare Phase
-- ----------------------------------------------------------------------------
function prepare()
   local drv = sysbench.sql.driver()
   local con = drv:connect()

   for t = 1, sysbench.opt.tables do
      local table_name = string.format("sbtest_json%d", t)
      print(string.format("Creating table '%s'...", table_name))

      con:query(string.format("DROP TABLE IF EXISTS %s", table_name))

      local create_query = string.format([[
         CREATE TABLE %s (
            id INT NOT NULL AUTO_INCREMENT,
            k INT NOT NULL,
            doc JSON NOT NULL,
            PRIMARY KEY (id),
            KEY k_idx (k)
         ) ENGINE=InnoDB
      ]], table_name)
      con:query(create_query)

      print(string.format("Inserting %d rows into '%s'...", sysbench.opt.table_size, table_name))

      local batch_size = 500
      local values = {}
      for i = 1, sysbench.opt.table_size do
         local doc = generate_json_doc(i, sysbench.opt.json_doc_size)
         table.insert(values, string.format("(%d, '%s')", i, doc))

         if i % batch_size == 0 or i == sysbench.opt.table_size then
            con:query(string.format("INSERT INTO %s (k, doc) VALUES %s", table_name, table.concat(values, ",")))
            values = {}
         end
      end

      if sysbench.opt.use_virtual_index then
         print(string.format("Adding virtual generated column + B-tree index on '%s'...", table_name))
         con:query(string.format([[
            ALTER TABLE %s
            ADD COLUMN v_status VARCHAR(16) AS (JSON_UNQUOTE(JSON_EXTRACT(doc, '$.profile.status'))) VIRTUAL,
            ADD INDEX idx_v_status (v_status)
         ]], table_name))
      end

   end
   con:disconnect()
   print("Prepare completed.")
end

-- ----------------------------------------------------------------------------
-- Cleanup Phase
-- ----------------------------------------------------------------------------
function cleanup()
   local drv = sysbench.sql.driver()
   local con = drv:connect()
   for t = 1, sysbench.opt.tables do
      local table_name = string.format("sbtest_json%d", t)
      print(string.format("Dropping table '%s'...", table_name))
      con:query(string.format("DROP TABLE IF EXISTS %s", table_name))
   end
   con:disconnect()
end

-- ----------------------------------------------------------------------------
-- Worker Thread Initialization
-- ----------------------------------------------------------------------------
function thread_init()
   drv = sysbench.sql.driver()
   con = drv:connect()
end

function thread_done()
   for t = 1, sysbench.opt.tables do
      stmt_point_select[t]:close()
      stmt_update_field[t]:close()
      stmt_insert[t]:close()
   end
   con:disconnect()
end

-- ----------------------------------------------------------------------------
-- Benchmark Event Loop (Transaction)
-- ----------------------------------------------------------------------------
function event()
   local t = sysbench.rand.uniform(1, sysbench.opt.tables)
   local table_name = string.format("sbtest_json%d", t)

   con:query("BEGIN")

   -- A. Point selects (measuring JSON path extraction performance)
   for i = 1, sysbench.opt.point_selects do
      local row_id = sysbench.rand.default(1, sysbench.opt.table_size)
      con:query(string.format([[
         SELECT JSON_UNQUOTE(JSON_EXTRACT(doc, '$.profile.name')),
                JSON_EXTRACT(doc, '$.profile.score')
         FROM %s WHERE id = ?
      ]], table_name, row_id))
   end

   -- B. Unindexed search scan or Indexed search (measuring filter efficiency)
   for i = 1, sysbench.opt.search_selects do
      if sysbench.opt.use_virtual_index then
         -- Indexed virtual column scan
         local status_pool = {"ACTIVE", "PENDING", "SUSPENDED", "CLOSED"}
         local st = status_pool[sysbench.rand.uniform(1, 4)]
         con:query(string.format([[
            SELECT id, v_status FROM %s WHERE v_status = '%s' LIMIT 20
         ]], table_name, st))
      else
         -- Unindexed full-scan search via JSON_CONTAINS
         local target_tag = string.format('"tag_%d"', sysbench.rand.uniform(1, 10))
         con:query(string.format([[
            SELECT id FROM %s
            WHERE JSON_CONTAINS(doc, '%s', '$.tags') = 1
            LIMIT 20
         ]], table_name, target_tag))
      end
   end

   -- C. Field Updates (measuring binary in-place update vs LOB rewrite)
   for i = 1, sysbench.opt.updates do
      local row_id = sysbench.rand.default(1, sysbench.opt.table_size)
      local new_score = sysbench.rand.uniform(1, 1000)
      local new_status = (new_score % 2 == 0) and "ACTIVE" or "CLOSED"
      con:query(string.format([[
         UPDATE %s
         SET doc = JSON_SET(doc, '$.profile.score', %d, '$.profile.status', %s)
         WHERE id = %d
      ]], table_name, new_score, new_status, row_id))
   end

   con:query("COMMIT")
end
