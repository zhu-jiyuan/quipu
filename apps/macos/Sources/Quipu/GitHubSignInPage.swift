import Foundation

extension GitHubSignIn {
    static let page = """
        <!doctype html>
        <html lang="\(usesChinese ? "zh-Hans" : "en")">
        <meta charset="utf-8">
        <title>Quipu</title>
        <link rel="icon" href="data:image/svg+xml;base64,\(Data(icon.utf8).base64EncodedString())">
        <style>
        :root { color-scheme: light; }
        body {
          margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 72px 24px; box-sizing: border-box;
          font: 15px/1.5 system-ui, -apple-system, sans-serif; color: #2f2c28;
          background: #f4f2ec fixed;
          background-image: linear-gradient(#dbe2ea 1px, transparent 1px), linear-gradient(90deg, #dbe2ea 1px, transparent 1px);
          background-size: 20px 20px;
        }
        main {
          position: relative; width: min(100%, 380px); box-sizing: border-box; padding: 0 36px 34px; text-align: center;
          background: #fdfcf8; border-radius: 18px;
          box-shadow: 0 1.5px 3px rgb(0 0 0 / .16), 0 24px 48px -24px rgb(47 44 40 / .4);
        }
        main > svg:first-child { width: 88px; height: 88px; margin-top: -44px; filter: drop-shadow(0 6px 10px rgb(0 0 0 / .2)); }
        h1 { margin: 18px 0 6px; font: 600 21px/1.35 ui-rounded, system-ui, -apple-system, sans-serif; text-wrap: balance; }
        p { margin: 0; color: #7a7772; }
        .sticker { position: absolute; width: 44px; height: 44px; overflow: visible; filter: drop-shadow(0 1px 1.2px rgb(0 0 0 / .25)); }
        .sticker path { stroke: #fdfcf8; stroke-width: 16; stroke-linejoin: round; paint-order: stroke; }
        .star { top: 22px; right: -18px; rotate: 12deg; }
        .heart { bottom: -16px; left: -16px; rotate: -10deg; width: 38px; height: 38px; }
        .cloud { bottom: -20px; right: 30px; rotate: 6deg; }
        @media (prefers-reduced-motion: no-preference) {
          main { animation: rise .6s cubic-bezier(.2, .8, .2, 1) both; }
          .sticker { animation: stick .5s cubic-bezier(.3, 1.6, .5, 1) both; }
          .star { animation-delay: .35s; } .heart { animation-delay: .5s; } .cloud { animation-delay: .65s; }
        }
        @keyframes rise { from { opacity: 0; translate: 0 14px; } }
        @keyframes stick { from { opacity: 0; scale: .3; } }
        </style>
        <main>
        \(icon)
        <h1>\(L("Return to Quipu to finish signing in."))</h1>
        <p>\(L("You can close this tab."))</p>
        <svg class="sticker star" viewBox="0 0 100 100"><path fill="#f6e3a1" d="M50 6L62.9 36.2L95.7 39.2L70.9 60.8L78.2 92.8L50 76L21.8 92.8L29.1 60.8L4.3 39.2L37.1 36.2Z"/></svg>
        <svg class="sticker heart" viewBox="0 0 100 100"><path fill="#f0c4bd" d="M50 90C24 73 5 58 5 38C5 10 40 6 50 26C60 6 95 10 95 38C95 58 76 73 50 90Z"/></svg>
        <svg class="sticker cloud" viewBox="0 0 100 100"><path fill="#cfdcc4" d="M24 76A18 18 0 1 1 24.2 40A23 23 0 0 1 69.1 36.6A20 20 0 1 1 74 76Z"/></svg>
        </main>
        """

    private static let icon = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="100 100 824 824" aria-hidden="true">\
        <clipPath id="i"><rect x="100" y="100" width="824" height="824" rx="185"/></clipPath>\
        <rect x="100" y="100" width="824" height="824" rx="185" fill="#f4f2ec"/>\
        <g clip-path="url(#i)"><circle cx="640" cy="480" r="248" fill="#e6c4ae"/>\
        <g fill="none" stroke="#1d1b18" stroke-linecap="round" stroke-linejoin="round">\
        <path stroke-width="26" d="M628 40C628 63.3 628 148.5 628 180C628 211.5 626.7 205.2 628 229C629.3 252.8 628.3 304.5 636 323\
        C643.7 341.5 662.3 342.8 674 340C685.7 337.2 705 318.3 706 306C707 293.7 692.3 269.5 680 266C667.7 262.5 642.8 275.8 632 285\
        C621.2 294.2 616.3 305.8 615 321C613.7 336.2 621.8 363 624 376C626.2 389 626 379.5 628 399C630 418.5 628.3 474.5 636 493\
        C643.7 511.5 662.3 512.8 674 510C685.7 507.2 705 488.3 706 476C707 463.7 692.3 439.5 680 436C667.7 432.5 642.8 445.8 632 455\
        C621.2 464.2 616.3 475.8 615 491C613.7 506.2 621.8 533 624 546C626.2 559 626 549.5 628 569C630 588.5 628.3 644.5 636 663\
        C643.7 681.5 662.3 682.8 674 680C685.7 677.2 705 658.3 706 646C707 633.7 692.3 609.5 680 606C667.7 602.5 642.8 615.8 632 625\
        C621.2 634.2 616.3 645.8 615 661C613.7 676.2 621.8 692.8 624 716C626.2 739.2 627.3 786 628 800"/>\
        <path stroke-width="28" d="M-68 820C-29.8 794.2 108.8 702 161 665C213.2 628 229.7 620 245 598C260.3 576 247.2 555.5 253 533\
        C258.8 510.5 269.2 475.5 280 463C290.8 450.5 310.2 449.8 318 458C325.8 466.2 325.8 493 327 512C328.2 531 308.7 572 325 572\
        C341.3 572 392.2 532.3 425 512C457.8 491.7 497 462.8 522 450C547 437.2 562.8 434.5 575 435C587.2 435.5 595.5 442.7 595 453\
        C594.5 463.3 591.7 478.5 572 497C552.3 515.5 500.3 546.7 477 564C453.7 581.3 432.2 587.5 432 601C431.8 614.5 470 629.2 476 645\
        C482 660.8 477.3 685.5 468 696C458.7 706.5 433 714.3 420 708C407 701.7 391.3 654.8 390 658C388.7 661.2 412.5 708.7 412 727\
        C411.5 745.3 399.2 761 387 768C374.8 775 351.2 777.7 339 769C326.8 760.3 316.2 714 314 716C311.8 718 328.7 765.2 326 781\
        C323.3 796.8 309.8 807 298 811C286.2 815 264.8 811.8 255 805C245.2 798.2 251.5 766.8 239 770C226.5 773.2 217.5 795.7 180 824\
        C142.5 852.3 41.7 920.7 14 940"/></g></g></svg>
        """
}
