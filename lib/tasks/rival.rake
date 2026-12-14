namespace :rival do
  desc "Ask Hackatime for everyone's recent days, now. (SyncActivityJob does this hourly by itself.)"
  task sync_activity: :environment do
    User.where.not(hackatime_uid: nil).find_each do |user|
      ActivitySync.call(user, force: true)
    end
  end

  desc "Fetch the Slack display name of everyone who hasn't got one yet, one a second (Slack's rate limit)."
  task sync_slack_names: :environment do
    User.where.not(slack_id: nil).where(slack_display_name: nil).find_each.with_index do |user, index|
      SyncSlackDisplayNameJob.set(wait: index.seconds).perform_later(user.id)
    end
  end

  desc "Pay last week's top 3 in the standings, if nobody has yet. (AwardStandingsJob does this daily by itself.)"
  task award_standings: :environment do
    awards = Standings.award!(Standings.current_week_start - 7)
    puts awards.map { "#{_1.place.ordinalize}: #{_1.user.display_name} +#{_1.pawns}" }
  end

  desc "Settle (and pay, if met) every due lock-in week, now. (SettleLockInsJob does this daily by itself.)"
  task settle_lock_ins: :environment do
    SettleLockInsJob.perform_now
  end
end
