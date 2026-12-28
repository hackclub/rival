# Settles (and pays, if met) every lock-in week that's due. Each person's
# Hackatime days are fetched first, so the week is judged on fresh hours, not
# whatever was stored when they last opened Rival. One that's been judged and
# is only waiting for its review costs no more than a look. Runs daily and does
# nothing until a week is due; settling is once only (LockIn#settle!).
class SettleLockInsJob < ApplicationJob
  queue_as :default

  def perform
    LockIn.due.includes(:user).find_each do |lock_in|
      ActivitySync.call(lock_in.user, force: true) if lock_in.seconds.nil?
      lock_in.settle!
    end
  end
end
