import 'dart:async';

import 'package:flutter/material.dart';
import 'package:loopin/screens/sectest.dart';
import 'package:loopin/screens/testpage.dart';

import 'home.dart';

class Splashscreen extends StatefulWidget {
  const Splashscreen({super.key});

  @override
  State<Splashscreen> createState() => _SplashscreenState();
}

class _SplashscreenState extends State<Splashscreen> {
  void initState() {
    super.initState();
    // Delay 3 seconds, then navigate to HomePage
    Timer(Duration(seconds: 3), () {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => HomePage()),
      );
    });
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color(0xff0d0d0d),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
                height: 100,
                width: 200,
                child: Image.asset("assets/images/Lloopin.png")),
            SizedBox(height: 0,),
            Text("Because one play is never enough!",style: TextStyle(color: Colors.white),)
          ],
        ),
      ),
    );
  }
}
