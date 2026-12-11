namespace :rival do
  desc "Ask Hackatime for everyone's recent days (streaks and standings). Run hourly."
  task sync_activity: :environment do
    User.where.not(hackatime_uid: nil).find_each do |user|
      ActivitySync.call(user, force: true)
    end
  end

  desc "Pay last week's top 3 in the standings, if nobody has yet. Run Monday after sync_activity."
  task award_standings: :environment do
    awards = Standings.award!(Standings.current_week_start - 7)
    puts awards.map { "#{_1.place.ordinalize}: #{_1.user.display_name} +#{_1.pawns}" }
  end

  desc "Settle (and pay, if met) every finished lock-in week. Run Monday after sync_activity."
  task settle_lock_ins: :environment do
    LockIn.settle_due!
  end
end
