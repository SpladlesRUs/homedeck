#ifndef RUNNER_ASYNC_TRACE_WRITER_H_
#define RUNNER_ASYNC_TRACE_WRITER_H_

#include <condition_variable>
#include <deque>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <utility>

// Keep diagnostic filesystem stalls off input/platform threads. The sink runs
// outside the queue lock; orderly shutdown drains every accepted line in order.
class AsyncTraceWriter {
 public:
  explicit AsyncTraceWriter(std::function<void(const std::string&)> sink)
      : sink_(std::move(sink)), worker_([this]() { Run(); }) {}
  AsyncTraceWriter(const AsyncTraceWriter&) = delete;
  AsyncTraceWriter& operator=(const AsyncTraceWriter&) = delete;

  ~AsyncTraceWriter() {
    {
      std::lock_guard<std::mutex> lock(mutex_);
      stopping_ = true;
    }
    ready_.notify_one();
    worker_.join();
  }

  void Append(std::string line) {
    {
      std::lock_guard<std::mutex> lock(mutex_);
      lines_.push_back(std::move(line));
    }
    ready_.notify_one();
  }

 private:
  void Run() {
    for (;;) {
      std::string line;
      {
        std::unique_lock<std::mutex> lock(mutex_);
        ready_.wait(lock, [this]() { return stopping_ || !lines_.empty(); });
        if (lines_.empty()) return;
        line = std::move(lines_.front());
        lines_.pop_front();
      }
      // Diagnostics must not terminate the input thread or the process.
      try {
        sink_(line);
      } catch (...) {
      }
    }
  }

  std::function<void(const std::string&)> sink_;
  std::mutex mutex_;
  std::condition_variable ready_;
  std::deque<std::string> lines_;
  bool stopping_ = false;
  std::thread worker_;
};

#endif  // RUNNER_ASYNC_TRACE_WRITER_H_
