-- ============================================================================
-- Common code for JSON benchmarks.
-- ============================================================================

-- (w) Axel XL Schwenke for MariaDB corporation

-- $Id$

function init()
   assert(event ~= nil,
          "this script is meant to be included by other JSON scripts and " ..
             "should not be called directly.")
end

if sysbench.cmdline.command == nil then
   error("Command is required. Supported commands: prepare, run, cleanup, help")
end

-- ----------------------------------------------------------------------------
-- Command-line options
-- ----------------------------------------------------------------------------
sysbench.cmdline.options = {
   tables =
      {"Number of tables", 1},
   table_size =
      {"Number of rows per table", 10000},
   json_doc_size =
      {"Approximate JSON payload size: 'small' (~500B), 'medium' (~4KB), 'large' (~16KB)", "medium"},
   use_virtual_index =
      {"Create a virtual generated column with B-Tree index", false},
   batch_size =
      {"number of statements per transaction", 10},
}

-- ----------------------------------------------------------------------------
-- JSON Payload Generator
-- ----------------------------------------------------------------------------
local status_list = {"ACTIVE", "PENDING", "SUSPENDED", "CLOSED"}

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
   con:disconnect()
end

