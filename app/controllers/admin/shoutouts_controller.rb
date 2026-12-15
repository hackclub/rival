# What's been posted in #rival and what's waiting (Shoutout).
class Admin::ShoutoutsController < Admin::BaseController
  def index
    @shoutouts = paginate(Shoutout.includes(:user).order(created_at: :desc, id: :desc))
    @queued_count = Shoutout.queued.count
    @posted_today = Shoutout.sent.where(posted_at: 1.day.ago..).count
  end
end
