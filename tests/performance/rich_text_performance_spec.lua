local libraryLoader = require("helpers.rich_text_library")

describe("LibRichTextEditor rendering performance", function()
  it("renders a 10,000-code-point document at maximum nesting within 100 ms p95", function()
    local lib, gui = libraryLoader.load()
    local viewer = assert_not_nil(gui:Create("RichTextViewer"))
    viewer:SetWidth(488)
    local depth = lib.MAX_DEPTH
    local opener, closer = "[[color=#AABBCC|", "]]"
    local payload = string.rep("x", 10000 - depth * (#opener + #closer))
    local source = string.rep(opener, depth) .. payload .. string.rep(closer, depth)
    local count, valid = lib.Document.CountCharacters(source)
    assert_true(valid)
    assert_equal(10000, count)

    local samples, parseSamples, layoutSamples, iterations = {}, {}, {}, 25
    for index = 1, iterations do
      local started = os.clock()
      local result, code = lib.Renderer.Render(source)
      local parsed = os.clock()
      local height, renderCode
      if result then
        height, renderCode = lib.FontStringRenderer.Render(viewer.html, result.blocks, 480)
      end
      local rendered = os.clock()
      samples[index], parseSamples[index], layoutSamples[index] =
        rendered - started, parsed - started, rendered - parsed
      assert_not_nil(result, code)
      assert_equal(payload, result.plainText)
      assert_not_nil(height, renderCode)
    end
    table.sort(samples)
    table.sort(parseSamples)
    table.sort(layoutSamples)
    local median, p95 = samples[math.ceil(iterations / 2)], samples[math.ceil(iterations * 0.95)]
    local parseP95 = parseSamples[math.ceil(iterations * 0.95)]
    local layoutP95 = layoutSamples[math.ceil(iterations * 0.95)]
    local environment = string.format("%s; %s", _VERSION, os.getenv("PROCESSOR_IDENTIFIER") or "processor not reported")
    io.write(string.format("METRIC rich_text bytes=%d characters=%d depth=%d iterations=%d median_ms=%.3f p95_ms=%.3f parse_p95_ms=%.3f layout_p95_ms=%.3f runtime=%s\n",
      #source, count, depth, iterations, median * 1000, p95 * 1000,
      parseP95 * 1000, layoutP95 * 1000, environment))
    assert_true(p95 <= 0.1, string.format("p95 %.3f ms exceeds 100 ms", p95 * 1000))
  end)
end)
