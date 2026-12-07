using System;

public static class CenmAuditOcrRaster
{
    public static byte[] IsolateStampRow(byte[] pixels, int width, int height, int variant)
    {
        var runs = new System.Collections.Generic.List<int[]>();
        int seedTop = height * (variant % 2 == 1 ? 24 : 28) / 100;
        int seedBottom = height * 49 / 100;
        int gap = height / 11;
        int top = height * (4 + (variant - 1) % 5 * 3) / 100;
        int bottom = height * (variant <= 5 ? 57 : 52) / 100;
        if (variant > 10)
        {
            int guide = FindDottedGuide(pixels, width, height);
            if (guide < 0) return null;
            seedTop = Math.Max(0, guide - height * 23 / 100);
            seedBottom = guide - height / 16;
            gap = height / 7;
            top = Math.Max(0, guide - height * 35 / 100);
            bottom = guide - (variant == 11 ? height / 32 : 0);
            if (variant >= 13)
            {
                top = Math.Max(0, guide - height * (variant == 13 ? 30 : 34) / 100);
                bottom = Math.Min(height, guide + height * 8 / 100);
            }
        }
        int minimumInk = Math.Max(3, height / 25);
        for (int x = 0; x < width; x++)
        {
            int count = 0;
            for (int y = seedTop; y < seedBottom; y++)
                if (pixels[(y * width + x) * 4 + 1] < 175) count++;
            if (count < minimumInk) continue;
            if (runs.Count > 0 && x - runs[runs.Count - 1][1] <= gap)
                runs[runs.Count - 1][1] = x;
            else
                runs.Add(new[] { x, x });
        }
        runs.RemoveAll(run => {
            int occupiedRows = 0;
            for (int y = height * 18 / 100; y < height * 56 / 100; y++)
            {
                for (int x = run[0]; x <= run[1]; x++)
                {
                    if (pixels[(y * width + x) * 4 + 1] >= 175) continue;
                    occupiedRows++;
                    break;
                }
            }
            return occupiedRows < height / 8;
        });
        int start = -1;
        for (int offset = 0; offset + 6 <= runs.Count; offset++)
        {
            int span = Center(runs[offset + 5]) - Center(runs[offset]);
            if (span < height * 3 / 2 || span > height * 5 / 2) continue;
            bool evenlySpaced = true;
            for (int i = 1; i < 6; i++)
            {
                int spacing = Center(runs[offset + i]) - Center(runs[offset + i - 1]);
                if (Math.Abs(spacing * 5 - span) > span / 4) evenlySpaced = false;
            }
            if (!evenlySpaced) continue;
            if (start >= 0) return null;
            start = offset;
        }
        if (start < 0) return null;
        var isolated = new byte[pixels.Length];
        for (int i = 0; i < isolated.Length; i++) isolated[i] = 255;
        int padding = height / 13;
        int pitch = height / 4;
        for (int i = start; i < start + 6; i++)
        {
            int[] run = runs[i];
            int center = Center(run);
            int boxRadius = Math.Min(pitch / 2, (run[1] - run[0]) / 2 + padding);
            int left = Math.Max(0, center - boxRadius);
            int right = Math.Min(width - 1, center + boxRadius);
            int destination = width / 2 + (i - start - 3) * pitch - boxRadius;
            if (destination < 0 || destination + right - left >= width) return null;
            for (int y = top; y < bottom; y++)
            {
                int offset = (y * width + left) * 4;
                Array.Copy(pixels, offset, isolated, (y * width + destination) * 4, (right - left + 1) * 4);
            }
        }
        return variant >= 13 ? CleanNumericField(isolated, width, height, false) : isolated;
    }

    private static int FindDottedGuide(byte[] pixels, int width, int height)
    {
        int bestRow = -1;
        int mostDots = 11;
        for (int y = height / 3; y < height * 2 / 3; y++)
        {
            int dots = 0;
            int start = -1;
            int firstDot = -1;
            int lastDot = -1;
            for (int x = 0; x <= width; x++)
            {
                bool ink = x < width && pixels[(y * width + x) * 4 + 1] < 175;
                if (ink && start < 0) start = x;
                if (ink || start < 0) continue;
                if (x - start <= Math.Max(2, height / 16))
                {
                    if (firstDot < 0) firstDot = start;
                    lastDot = start;
                    dots++;
                }
                start = -1;
            }
            if (dots <= mostDots || lastDot - firstDot < width / 2) continue;
            mostDots = dots;
            bestRow = y;
        }
        return bestRow;
    }

    private static int Center(int[] run)
    {
        return (run[0] + run[1]) / 2;
    }

    public static byte[] CleanNumericField(byte[] pixels, int width, int height, bool allowClippedTop)
    {
        int pixelCount = width * height;
        var ink = new bool[pixelCount];
        for (int index = 0; index < pixelCount; index++)
        {
            int offset = index * 4;
            ink[index] = Math.Min(pixels[offset], Math.Min(pixels[offset + 1], pixels[offset + 2])) < 175;
        }

        var clean = new byte[pixels.Length];
        for (int index = 0; index < clean.Length; index++) clean[index] = 255;
        var component = new int[pixelCount];
        int minimumHeight = Math.Max(5, height / 7);

        for (int origin = 0; origin < pixelCount; origin++)
        {
            if (!ink[origin]) continue;
            int count = 1;
            component[0] = origin;
            ink[origin] = false;
            int left = width, right = 0, top = height, bottom = 0;
            for (int position = 0; position < count; position++)
            {
                int index = component[position];
                int x = index % width;
                int y = index / width;
                left = Math.Min(left, x);
                right = Math.Max(right, x);
                top = Math.Min(top, y);
                bottom = Math.Max(bottom, y);
                for (int row = Math.Max(0, y - 1); row <= Math.Min(height - 1, y + 1); row++)
                {
                    for (int column = Math.Max(0, x - 1); column <= Math.Min(width - 1, x + 1); column++)
                    {
                        int neighbor = row * width + column;
                        if (!ink[neighbor]) continue;
                        ink[neighbor] = false;
                        component[count++] = neighbor;
                    }
                }
            }

            // Keep full-height glyphs and discard guide dots or clipped adjacent text.
            if (bottom - top + 1 < minimumHeight || left == 0 ||
                (top == 0 && (!allowClippedTop || right - left + 1 > height / 2)) ||
                right == width - 1 || bottom == height - 1) continue;
            for (int position = 0; position < count; position++)
            {
                int offset = component[position] * 4;
                clean[offset] = clean[offset + 1] = clean[offset + 2] = 0;
            }
        }
        return clean;
    }
}
