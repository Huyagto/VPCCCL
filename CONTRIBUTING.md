# Hướng dẫn đóng góp

## Quy ước commit

Dùng Conventional Commits, mô tả ngắn gọn thay đổi bằng tiếng Anh và giữ mỗi commit tập trung vào một mục đích:

```text
<type>(<scope>): <summary>
```

Ví dụ: `feat(office): add storage selection`, `fix(pdf): preserve original document`, `docs: update build guide`, `test(database): cover schema migration`, `chore: refresh release scripts`.

Các type thường dùng: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `style`, `perf`, `build`, `ci`. Scope có thể bỏ nếu không cần. Dùng động từ chủ động; tránh message chung chung như `update`, `fix bug` hoặc `final`.

## Nhánh và pull request

- Tạo nhánh từ `main`: `feat/<ten-ngan>`, `fix/<ten-ngan>`, `docs/<ten-ngan>` hoặc `chore/<ten-ngan>`.
- Mỗi pull request nên tập trung vào một thay đổi, ghi rõ mục tiêu, phạm vi, cách kiểm tra và ảnh chụp nếu thay đổi giao diện.
- Chạy test phù hợp. Không commit dữ liệu cá nhân, database, PDF người dùng, secrets hoặc artefact build ngoài chủ đích phát hành.
- Giữ rõ ranh giới giữa mã ứng dụng (`office/`), tài liệu (`docs/`, `office/`) và kiểm thử (`tests/`). Không tự ý xóa `legacy/` hoặc dữ liệu lịch sử.

## Kiểm tra

Chạy các bài test Office được nêu trong `README.md` trước khi gửi thay đổi. Ghi rõ nếu môi trường hiện tại không hỗ trợ một bước kiểm tra.