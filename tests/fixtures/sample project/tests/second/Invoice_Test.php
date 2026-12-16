<?php

namespace Fixture\Second_Area;

use PHPUnit\Framework\TestCase;

final class Invoice_Test extends TestCase
{
    public function test_total(): void
    {
        self::assertSame(2, 1 + 1);
    }
}
