# 15:00 종가배팅 판정 자료 수집. 사용: CLOSING_BET_MODE=final|prelim CLOSING_BET_PREVIEW=1 bin/rails runner script/closing_bet/screen.rb
mode = ENV.fetch("CLOSING_BET_MODE", "final")
preview = ENV["CLOSING_BET_PREVIEW"] == "1"
puts ClosingBet::Screening.new.run!(mode: mode, preview: preview)
