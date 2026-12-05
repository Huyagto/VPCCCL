using System;

public static class CenmAuditOcrRaster
{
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
