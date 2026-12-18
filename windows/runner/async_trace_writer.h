#ifndef RUNNER_ASYNC_TRACE_WRITER_H_
#define RUNNER_ASYNC_TRACE_WRITER_H_
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <utility>

// Cancel must unblock the sink without accessing destroyed state. Production
// uses cancellable shared memory/events with an owned helper process, never disk I/O here.
class AsyncTraceWriter {
 public:
  struct Status {
    uint64_t accepted, completed, failed, dropped;
    size_t resident_bytes, resident_lines;
  };
  using Sink = std::function<bool(uint64_t, const std::string&)>;
  using Cancel = std::function<void(std::thread::native_handle_type)>;
  using Observer = std::function<void(const Status&)>;
  AsyncTraceWriter(Sink sink, Cancel cancel, size_t max_bytes = 1024 * 1024,
                   size_t max_lines = 1024, Observer observer = {})
      : sink_(std::move(sink)), cancel_(std::move(cancel)),
        observer_(std::move(observer)),
        max_bytes_(max_bytes), max_lines_(max_lines),
        worker_([this]() { Run(); }) {}
  AsyncTraceWriter(const AsyncTraceWriter&) = delete;
  AsyncTraceWriter& operator=(const AsyncTraceWriter&) = delete;
  ~AsyncTraceWriter() {
    std::unique_lock<std::mutex> lock(mutex_);
    stopping_ = true;
    ready_.notify_one();
    if (!finished_.wait_for(lock, std::chrono::milliseconds(200),
                            [this]() { return stopped_; })) {
      aborting_ = true;
      for (const auto& line : lines_) resident_bytes_ -= line.text.size();
      resident_lines_ -= lines_.size();
      dropped_ += lines_.size();
      lines_.clear();
      Publish();
      lock.unlock();
      cancel_(worker_.native_handle());
    } else {
      lock.unlock();
    }
    worker_.join();
  }
  bool Append(const std::string& line) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (stopping_ || line.size() > 65536 ||
        line.size() > max_bytes_ - resident_bytes_ || resident_lines_ >= max_lines_) {
      ++dropped_;
      Publish();
      return false;
    }
    // Publish admission before enqueueing: termination cannot leave an
    // accepted queued record invisible to the retained terminal ledger.
    ++accepted_;
    resident_bytes_ += line.size();
    ++resident_lines_;
    Publish();
    lines_.push_back({accepted_, line});
    ready_.notify_one();
    return true;
  }
  Status GetStatus() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return {accepted_, completed_, failed_, dropped_, resident_bytes_, resident_lines_};
  }
 private:
  struct Line { uint64_t sequence; std::string text; };
  // Called under mutex_; observer must be nonthrowing, bounded memory-only
  // bookkeeping and must not reenter the writer.
  void Publish() {
    if (observer_) observer_({accepted_, completed_, failed_, dropped_,
                              resident_bytes_, resident_lines_});
  }
  void Run() {
    for (;;) {
      Line line;
      {
        std::unique_lock<std::mutex> lock(mutex_);
        ready_.wait(lock, [this]() { return stopping_ || !lines_.empty(); });
        if (aborting_ || lines_.empty()) {
          stopped_ = true;
          finished_.notify_all();
          return;
        }
        line = std::move(lines_.front());
        lines_.pop_front();
      }
      bool ok = false;
      try { ok = sink_(line.sequence, line.text); } catch (...) {}
      {
        std::lock_guard<std::mutex> lock(mutex_);
        if (ok) ++completed_; else ++failed_;
        resident_bytes_ -= line.text.size();
        --resident_lines_;
        Publish();
      }
    }
  }
  Sink sink_;
  Cancel cancel_;
  Observer observer_;
  const size_t max_bytes_, max_lines_;
  mutable std::mutex mutex_;
  std::condition_variable ready_, finished_;
  std::deque<Line> lines_;
  uint64_t accepted_ = 0, completed_ = 0, failed_ = 0, dropped_ = 0;
  size_t resident_bytes_ = 0, resident_lines_ = 0;
  bool stopping_ = false, aborting_ = false, stopped_ = false;
  std::thread worker_;
};
#endif
