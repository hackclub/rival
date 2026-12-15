# Posts the next shoutout in #rival if one is due and the channel's had a
# breather (Shoutout.post_next!). Runs every couple of minutes; one at a time,
# so two runs can't both decide it's their turn.
class PostShoutoutsJob < ApplicationJob
  queue_as :default

  limits_concurrency to: 1, key: ->(*) { "post_shoutouts" }, duration: 5.minutes, on_conflict: :discard

  def perform = Shoutout.post_next!
end
