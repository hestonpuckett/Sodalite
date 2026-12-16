/* Outlined PuckFlix lettering in the original 785-unit artwork space. */
static void letter_u(CGContextRef g) {
    move(g, 141, 38);
    line(g, 161, 38);
    quad(g, 168, 38, 168, 45);
    line(g, 168, 97);
    curve(g, 168, 110, 174.5, 117, 186.5, 117);
    curve(g, 198.5, 117, 205, 110, 205, 97);
    line(g, 205, 45);
    quad(g, 205, 38, 212, 38);
    line(g, 231, 38);
    quad(g, 238, 38, 238, 45);
    line(g, 238, 99);
    curve(g, 238, 128.5, 218, 147, 186.5, 147);
    curve(g, 155, 147, 135, 128.5, 135, 99);
    line(g, 135, 45);
    quad(g, 135, 38, 141, 38);
    closePath(g);
}
static void letter_c(CGContextRef g) {
    move(g, 343.8, 49);
    quad(g, 347.6, 52.5, 344.2, 57.2);
    line(g, 333.5, 72.8);
    quad(g, 330, 77.5, 325.6, 74.1);
    curve(g, 319, 69, 312.8, 66.2, 304.2, 66.2);
    curve(g, 290.2, 66.2, 280, 77.2, 280, 91.1);
    curve(g, 280, 105, 290.2, 116.3, 304.2, 116.3);
    curve(g, 312.6, 116.3, 319.1, 113.4, 325.8, 108.3);
    quad(g, 330, 104.9, 333.5, 109.6);
    line(g, 344.6, 125);
    quad(g, 348.1, 129.5, 344.2, 133);
    curve(g, 333.1, 142.6, 319.8, 147, 303.2, 147);
    curve(g, 271.6, 147, 247, 123, 247, 91.1);
    curve(g, 247, 59.2, 271.6, 35.4, 303.2, 35.4);
    curve(g, 319.3, 35.4, 333.3, 40, 343.8, 49);
    closePath(g);
}
static void letter_k(CGContextRef g) {
    move(g, 362, 0);
    line(g, 381, 0);
    quad(g, 388, 0, 388, 7);
    line(g, 388, 74);
    line(g, 419, 42);
    quad(g, 422.7, 38, 428, 38);
    line(g, 454, 38);
    quad(g, 462, 38, 456.6, 44.4);
    line(g, 416, 86.8);
    line(g, 458.4, 137.1);
    quad(g, 463.9, 144, 455.5, 144);
    line(g, 427, 144);
    quad(g, 421.4, 144, 418, 139.6);
    line(g, 394, 108.7);
    line(g, 388, 114.8);
    line(g, 388, 137);
    quad(g, 388, 144, 381, 144);
    line(g, 362, 144);
    quad(g, 355, 144, 355, 137);
    line(g, 355, 7);
    quad(g, 355, 0, 362, 0);
    closePath(g);
}
static void letter_F(CGContextRef g) {
    move(g, 482, 0);
    line(g, 559, 0);
    quad(g, 567, 0, 567, 8);
    line(g, 567, 23);
    quad(g, 567, 31, 559, 31);
    line(g, 505, 31);
    line(g, 505, 59);
    line(g, 551, 59);
    quad(g, 559, 59, 559, 67);
    line(g, 559, 82);
    quad(g, 559, 90, 551, 90);
    line(g, 505, 90);
    line(g, 505, 136);
    quad(g, 505, 144, 497, 144);
    line(g, 478, 144);
    quad(g, 470, 144, 470, 136);
    line(g, 470, 12);
    quad(g, 470, 0, 482, 0);
    closePath(g);
}
static void letter_l(CGContextRef g) {
    move(g, 587, 0);
    line(g, 606, 0);
    quad(g, 613, 0, 613, 7);
    line(g, 613, 137);
    quad(g, 613, 144, 606, 144);
    line(g, 587, 144);
    quad(g, 580, 144, 580, 137);
    line(g, 580, 7);
    quad(g, 580, 0, 587, 0);
    closePath(g);
}
static void letter_i(CGContextRef g) {
    CGContextAddEllipseInRect(g, CGRectMake(628,-3,35,35));
    move(g, 636, 42);
    line(g, 655, 42);
    quad(g, 662, 42, 662, 49);
    line(g, 662, 137);
    quad(g, 662, 144, 655, 144);
    line(g, 636, 144);
    quad(g, 629, 144, 629, 137);
    line(g, 629, 49);
    quad(g, 629, 42, 636, 42);
    closePath(g);
}
static void letter_x(CGContextRef g) {
    move(g, 680, 38);
    line(g, 705, 38);
    quad(g, 711, 38, 713.5, 42.6);
    line(g, 729, 66.5);
    line(g, 745, 42.6);
    quad(g, 748, 38, 753.5, 38);
    line(g, 778, 38);
    quad(g, 786, 38, 781.3, 45.1);
    line(g, 749.4, 89.8);
    line(g, 782.7, 137);
    quad(g, 787.4, 144, 779, 144);
    line(g, 754, 144);
    quad(g, 748, 144, 745, 139);
    line(g, 728.6, 113.4);
    line(g, 712, 139);
    quad(g, 709, 144, 703.5, 144);
    line(g, 679, 144);
    quad(g, 670.6, 144, 675.3, 137);
    line(g, 708.6, 90.3);
    line(g, 676.5, 45.1);
    quad(g, 671.5, 38, 680, 38);
    closePath(g);
}
