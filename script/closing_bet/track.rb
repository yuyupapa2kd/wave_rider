# 종가배팅 후보의 D+1~D+3 결과 수집. 사용: bin/rails runner script/closing_bet/track.rb
puts ClosingBet::OutcomeTracker.new.run!
