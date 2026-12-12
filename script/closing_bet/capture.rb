mode = ENV.fetch("CLOSING_BET_MODE", "initial")
preview = ENV["CLOSING_BET_PREVIEW"] == "1"
limit = preview ? ENV.fetch("CLOSING_BET_LIMIT", "100").to_i.clamp(1, 100) : 100
puts ClosingBet::MarketData.new.capture!(mode: mode, preview: preview, limit: limit)
